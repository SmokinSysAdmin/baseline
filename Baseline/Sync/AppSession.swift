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
        case ready(LedgerContext)
    }

    private(set) var phase: Phase = .starting

    /// A user-facing message for the last failed step, if any.
    var errorMessage: String?

    /// While a create or join request is in flight.
    private(set) var isWorking = false

    @ObservationIgnored private let client: SupabaseClient
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var authTask: Task<Void, Never>?
    @ObservationIgnored private var userID: UUID?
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
        Self.logger.error("Sign-in failed: \(String(describing: error), privacy: .public)")
        errorMessage = Self.message(for: error)
    }

    // MARK: - Households

    func createHousehold(named name: String) async {
        await run("create household") {
            let id: UUID = try await self.client
                .rpc("create_household", params: ["household_name": name])
                .execute()
                .value
            return id
        }
    }

    func joinHousehold(code: String) async {
        await run("join household") {
            let id: UUID = try await self.client
                .rpc("accept_household_invite", params: ["invite_code": code])
                .execute()
                .value
            return id
        }
    }

    /// Creates a single-use invite code for the current household.
    func makeInviteCode() async throws -> String {
        guard case .ready(let context) = phase else { throw ServiceError.refused(reason: "Not in a household.") }
        struct Invite: Decodable { let code: String }
        let invite: Invite = try await client
            .from("household_invites")
            .insert(["household_id": context.householdID.ledgerText])
            .select("code")
            .single()
            .execute()
            .value
        return invite.code
    }

    func signOut() async {
        do {
            try await client.auth.signOut()
        } catch {
            // Signing out locally still matters when the server is unreachable.
            Self.logger.error("Remote sign-out failed: \(String(describing: error), privacy: .public)")
            await leave()
        }
    }

    // MARK: - Private

    private func householdKey(for userID: UUID) -> String {
        "baseline.session.householdID.\(userID.ledgerText)"
    }

    private func enter(userID: UUID) async {
        if case .ready = phase, self.userID == userID { return }
        self.userID = userID
        errorMessage = nil
        if let saved = defaults.string(forKey: householdKey(for: userID)).flatMap(UUID.init(uuidString:)) {
            await open(householdID: saved, userID: userID)
            return
        }
        do {
            struct Household: Decodable { let id: UUID }
            let households: [Household] = try await client.from("households").select("id").execute().value
            if let first = households.first {
                await open(householdID: first.id, userID: userID)
            } else {
                phase = .choosingHousehold
            }
        } catch {
            Self.logger.error("Household lookup failed: \(String(describing: error), privacy: .public)")
            errorMessage = "Couldn't reach Baseline's server to find your household. Check your connection and try again."
            phase = .choosingHousehold
        }
    }

    private func run(_ operation: String, _ request: @escaping () async throws -> UUID) async {
        guard let userID else {
            phase = .signedOut
            return
        }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let householdID = try await request()
            await open(householdID: householdID, userID: userID)
        } catch {
            Self.logger.error("\(operation, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            errorMessage = Self.message(for: error)
        }
    }

    private func open(householdID: UUID, userID: UUID) async {
        defaults.set(householdID.ledgerText, forKey: householdKey(for: userID))
        let store = LedgerStore(database: database, householdID: householdID)
        store.start()
        phase = .ready(LedgerContext(database: database, householdID: householdID, store: store))
        do {
            try await database.connect(connector: SupabaseConnector(client: client))
        } catch {
            // Offline is normal; PowerSync keeps retrying on its own.
            Self.logger.error("Sync connect failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func leave() async {
        if case .ready(let context) = phase {
            context.store.stop()
        }
        if let userID {
            defaults.removeObject(forKey: householdKey(for: userID))
        }
        userID = nil
        do {
            // The next person to sign in on this phone must not see this ledger.
            try await database.disconnectAndClear()
        } catch {
            Self.logger.error("Clearing the local ledger failed: \(String(describing: error), privacy: .public)")
        }
        phase = .signedOut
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

    private static func message(for error: Error) -> String {
        if let postgrest = error as? PostgrestError, postgrest.code == "P0002" {
            return "That invite code isn't valid. Codes work once and expire after 7 days."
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
    let store: LedgerStore

    var writer: LedgerWriter { LedgerWriter(database: database, householdID: householdID) }
}
