import Foundation
import Observation
import os
import PowerSync
import Supabase

/// Who is signed in, which household they are in, and the open ledger.
///
/// ## Offline launches
/// The Supabase session lives in the Keychain and the chosen household id in
/// `UserDefaults`, so a signed-in user goes straight to their ledger with no
/// network at all. Only the first sign-in, and creating or joining a
/// household, need a connection.
@Observable
@MainActor
final class AppSession {

    enum Phase {
        /// Reading the stored session.
        case starting
        case signedOut
        /// Signed in, not yet a member of any household.
        case choosingHousehold
        /// Signed in, but the server could not be asked which household the
        /// user is in. Offering Create here would make a returning user a
        /// second household, so the only way on is Retry.
        case householdLookupFailed
        case ready(LedgerContext)
    }

    private(set) var phase: Phase = .starting

    /// A user-facing message for the last failed step, if any.
    var errorMessage: String?

    /// While a create or join request is in flight.
    private(set) var isWorking = false

    /// Bumped when the open household's ledger is replaced wholesale, such as
    /// after it is erased, so the signed-in screens rebuild from scratch.
    private(set) var ledgerGeneration = 0

    /// Set by ``eraseHousehold(confirmingName:)``: the next first-run check
    /// waits for the erased rows to leave this phone before deciding.
    @ObservationIgnored private(set) var expectsEmptyLedger = false

    @ObservationIgnored private let client: SupabaseClient
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var authTask: Task<Void, Never>?
    @ObservationIgnored private var userID: UUID?
    @ObservationIgnored private var gate: LedgerGate?

    /// Set when wiping the local ledger at sign-out failed. Nobody may open a
    /// ledger on this phone again until a retry of the wipe succeeds.
    private static let wipePendingKey = "baseline.session.wipePending"

    @ObservationIgnored private lazy var database: any PowerSyncDatabaseProtocol =
        PowerSyncDatabase(schema: LedgerSchema.schema, dbFilename: "baseline-ledger.sqlite")

    private static let logger = Logger(subsystem: "com.unsecureconnection.baseline", category: "session")

    init(client: SupabaseClient = Backend.supabase, defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
    }

    // MARK: - Lifecycle

    /// Resolves the stored session and follows sign-in and sign-out events.
    func start() {
        guard authTask == nil else { return }
        authTask = Task { [weak self] in
            guard let client = self?.client else { return }
            for await (event, session) in client.auth.authStateChanges {
                // `self` is weak; stop following events once the session is gone.
                guard let self else { return }
                switch event {
                case .initialSession, .signedIn:
                    if let session {
                        await self.enter(userID: session.user.id)
                    } else {
                        self.phase = .signedOut
                    }
                case .signedOut:
                    await self.leave()
                default:
                    break
                }
            }
        }
    }

    // MARK: - Signing in

    /// Completes Sign in with Apple with the identity token Apple returned and
    /// the unhashed nonce whose hash went into the request.
    func signInWithApple(idToken: String, nonce: String) async {
        await authenticate("Apple sign-in") {
            _ = try await self.client.auth.signInWithIdToken(
                credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce)
            )
        }
    }

    /// Opens Google's sign-in page in a secure browser sheet.
    func signInWithGoogle() async {
        await authenticate("Google sign-in") {
            _ = try await self.client.auth.signInWithOAuth(provider: .google, redirectTo: Backend.authCallbackURL)
        }
    }

    /// Emails a 6-digit sign-in code, creating the account on first use.
    func sendEmailCode(to email: String) async -> Bool {
        var sent = false
        await authenticate("email code") {
            try await self.client.auth.signInWithOTP(email: email)
            sent = true
        }
        return sent
    }

    func verifyEmailCode(_ code: String, for email: String) async {
        await authenticate("email verification") {
            _ = try await self.client.auth.verifyOTP(email: email, token: code, type: .email)
        }
    }

    /// Reports a sign-in failure to the user. Leaving the provider's sheet is
    /// not a failure and says nothing.
    func reportSignInFailure(_ error: Error) {
        guard !Self.isCancellation(error) else { return }
        Self.log("Sign-in failed", error)
        errorMessage = Self.message(for: error)
    }

    // MARK: - Households

    /// Asks the server again which household the user is in.
    func retryHouseholdLookup() async {
        guard let userID else { return }
        await lookUpHousehold(userID: userID)
    }

    func createHousehold(named name: String) async {
        await run("create household") {
            // The person creating it chooses its accounts and categories in
            // first-run setup, so the server seeds only Uncategorized.
            struct Params: Encodable {
                let household_name: String
                let seed_defaults: Bool
            }
            let id: UUID = try await self.client
                .rpc("create_household", params: Params(household_name: name, seed_defaults: false))
                .execute()
                .value
            return id
        }
    }

    func joinHousehold(code: String) async {
        await run("join household") {
            // A wrong, used or expired code returns null rather than an error,
            // so the server can count the attempt.
            let id: UUID? = try await self.client
                .rpc("accept_household_invite", params: ["invite_code": code])
                .execute()
                .value
            guard let id else { throw InviteRejected() }
            return id
        }
    }

    /// Creates a single-use invite code for the current household.
    func makeInviteCode() async throws -> String {
        guard case .ready(let context) = phase else { throw ServiceError.refused(reason: "Not in a household.") }
        return try await client
            .rpc("create_invite", params: ["target_household": context.householdID.ledgerText])
            .execute()
            .value
    }

    /// How many local changes have not reached the server yet. Signing out
    /// discards them, so the sign-out screen says so first.
    func unsyncedChangeCount() async -> Int {
        guard case .ready(let context) = phase else { return 0 }
        return (try? await context.database.get(
            sql: "SELECT count(*) FROM ps_crud", parameters: []
        ) { row in try row.getInt(index: 0) }) ?? 0
    }

    /// The signed-in user, while there is one.
    var currentUserID: UUID? { userID }

    // MARK: - Starting over

    /// Empties the household's ledger on the server, for every member, and
    /// sends this phone back through the tutorial and setup. Owners only;
    /// `name` must match the household's name.
    func eraseHousehold(confirmingName name: String) async throws {
        guard case .ready(let context) = phase else { return }
        struct Params: Encodable {
            let target_household: String
            let confirm_name: String
        }
        _ = try await client
            .rpc("erase_household", params: Params(target_household: context.householdID.ledgerText, confirm_name: name))
            .execute()
        FirstRunFlags.reset(userID: userID)
        expectsEmptyLedger = true
        ledgerGeneration += 1
    }

    func consumeExpectsEmptyLedger() -> Bool {
        defer { expectsEmptyLedger = false }
        return expectsEmptyLedger
    }

    /// Permanently deletes this user's login and every household they
    /// created, then signs this phone out.
    func deleteAccount() async throws {
        struct Result: Decodable { let deleted: Bool }
        // Functions are invoked with POST and the user's access token.
        let result: Result = try await client.functions.invoke("delete-account")
        guard result.deleted else { throw ServiceError.refused(reason: "Your account wasn't deleted. Please try again.") }
        FirstRunFlags.reset(userID: userID)
        // The login no longer exists, so only the local session is removed;
        // the sign-out event then wipes this phone's copy of the ledger.
        try? await client.auth.signOut(scope: .local)
    }

    /// Signs out of this phone only. Other family members' phones, and this
    /// user's other devices, stay signed in. Works offline: the local session
    /// is removed whether or not the server can be told.
    func signOut() async {
        do {
            try await client.auth.signOut(scope: .local)
        } catch {
            Self.log("Sign-out failed", error)
            await leave()
        }
    }

    // MARK: - Private

    private func householdKey(for userID: UUID) -> String {
        "baseline.session.householdID.\(userID.ledgerText)"
    }

    private func enter(userID: UUID) async {
        if self.userID == userID, case .ready = phase { return }
        if let previous = self.userID, previous != userID {
            // A different person on this phone: never let them see the last
            // one's ledger, even for a moment.
            await leave()
        }
        self.userID = userID
        errorMessage = nil
        guard await wipeIfPending() else { return }
        if let saved = defaults.string(forKey: householdKey(for: userID)).flatMap(UUID.init(uuidString:)) {
            await open(householdID: saved, userID: userID)
            return
        }
        await lookUpHousehold(userID: userID)
    }

    private func lookUpHousehold(userID: UUID) async {
        isWorking = true
        defer { isWorking = false }
        do {
            struct Household: Decodable { let id: UUID }
            // Oldest first, so the choice is the same on every launch.
            let households: [Household] = try await client
                .from("households")
                .select("id")
                .order("created_at")
                .execute()
                .value
            errorMessage = nil
            if let first = households.first {
                await open(householdID: first.id, userID: userID)
            } else {
                phase = .choosingHousehold
            }
        } catch {
            Self.log("Household lookup failed", error)
            errorMessage = "Couldn't reach Baseline's server to find your household. Check your connection and try again."
            phase = .householdLookupFailed
        }
    }

    private func run(_ operation: String, _ request: @escaping () async throws -> UUID) async {
        guard let userID else {
            phase = .signedOut
            return
        }
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let householdID = try await request()
            await open(householdID: householdID, userID: userID)
        } catch {
            Self.log("\(operation) failed", error)
            errorMessage = Self.message(for: error)
        }
    }

    private func open(householdID: UUID, userID: UUID) async {
        if case .ready(let current) = phase {
            if current.householdID == householdID { return }
            current.store.stop()
            current.gate.close()
        }
        defaults.set(householdID.ledgerText, forKey: householdKey(for: userID))
        let gate = LedgerGate()
        self.gate = gate
        let store = LedgerStore(database: database, householdID: householdID)
        store.start()
        phase = .ready(LedgerContext(
            database: database, householdID: householdID, userID: userID, store: store, gate: gate
        ))
        do {
            try await database.connect(connector: SupabaseConnector(client: client))
        } catch {
            // Offline is normal; PowerSync keeps retrying on its own.
            Self.log("Sync connect failed", error)
        }
    }

    private func leave() async {
        // Closed first, so no write can land in the ledger while it is wiped.
        gate?.close()
        gate = nil
        if case .ready(let context) = phase {
            context.store.stop()
        }
        if let userID {
            defaults.removeObject(forKey: householdKey(for: userID))
        }
        userID = nil
        phase = .signedOut
        defaults.set(true, forKey: Self.wipePendingKey)
        _ = await wipeIfPending()
    }

    /// Clears the local ledger if a previous wipe did not finish. Returns
    /// `false`, with a message, when it still cannot.
    private func wipeIfPending() async -> Bool {
        guard defaults.bool(forKey: Self.wipePendingKey) else { return true }
        do {
            // The next person to sign in on this phone must not see this ledger.
            try await database.disconnectAndClear()
            defaults.set(false, forKey: Self.wipePendingKey)
            return true
        } catch {
            Self.log("Clearing the local ledger failed", error)
            errorMessage = "Couldn't clear the previous ledger from this phone. Close Baseline and open it again."
            phase = .signedOut
            return false
        }
    }

    private func authenticate(_ operation: String, _ attempt: @escaping () async throws -> Void) async {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            try await attempt()
        } catch {
            reportSignInFailure(error)
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        // ASAuthorizationError.canceled and ASWebAuthenticationSessionError.canceledLogin.
        return (nsError.domain == "com.apple.AuthenticationServices.AuthorizationError" && nsError.code == 1001)
            || (nsError.domain == "com.apple.AuthenticationServices.WebAuthenticationSession" && nsError.code == 1)
    }

    /// Errors can quote rows (Postgres constraint details) or email addresses,
    /// so only their type is public in the log.
    private static func log(_ what: String, _ error: Error) {
        logger.error("\(what, privacy: .public): \(String(describing: type(of: error)), privacy: .public) \(String(describing: error), privacy: .private)")
    }

    private struct InviteRejected: Error {}

    private static func message(for error: Error) -> String {
        if error is InviteRejected {
            return "That invite code isn't valid. Codes work once and expire after 7 days."
        }
        // Raised on purpose by the server with words meant for a person:
        // too many wrong codes, or the household limit.
        if let postgrest = error as? PostgrestError, postgrest.code == "P0001" {
            return postgrest.message
        }
        if error is URLError {
            return "You're offline. Connect to the internet and try again."
        }
        if let auth = error as? AuthError, case .api(let message, _, _, _) = auth {
            return message
        }
        return "Something went wrong. Please try again."
    }
}

/// Everything a signed-in screen needs to read and write the ledger.
struct LedgerContext {
    let database: any PowerSyncDatabaseProtocol
    let householdID: UUID
    let userID: UUID
    let store: LedgerStore
    var gate = LedgerGate()

    var writer: LedgerWriter { LedgerWriter(database: database, householdID: householdID, gate: gate) }
}

/// Closed when the user signs out, so a write already on its way cannot land
/// in a ledger that is being wiped.
final class LedgerGate: @unchecked Sendable {
    private let lock = NSLock()
    private var closed = false

    var isOpen: Bool { lock.withLock { !closed } }

    func close() { lock.withLock { closed = true } }
}
