import Supabase
import SwiftUI

/// The shared household: its name, inviting a family member, and signing out.
///
/// ## Why invites are a code and not a link
/// A family member types the code into their own phone after signing in, which
/// works however it reached them — read aloud, texted, written down. A code is
/// single-use and expires after 7 days, so one shared in a group chat cannot be
/// reused later.
struct HouseholdSettingsSection: View {

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(TourController.self) private var tour: TourController?

    @State private var inviteCode: String?
    @State private var isCreatingInvite = false
    @State private var isConfirmingSignOut = false
    @State private var errorMessage: String?
    @State private var unsyncedChanges = 0
    @State private var isShowingTutorial = false

    // Each alert, dialog and cover hangs off the button that raises it: in a
    // List, a modifier on the Section is copied onto every row.
    var body: some View {
        SwiftUI.Section {
            if let errorMessage {
                ErrorBanner(message: errorMessage) { self.errorMessage = nil }
                    .settingsRowChrome()
            }

            Button {
                Task { await createInvite() }
            } label: {
                row(title: "Invite a family member", symbol: "person.badge.plus")
            }
            .tourTarget(.inviteRow)
            .disabled(isCreatingInvite || appEnvironment.session == nil)
            .settingsRowChrome()
            .alert(
                "Invite code",
                isPresented: Binding(get: { inviteCode != nil }, set: { if !$0 { inviteCode = nil } }),
                presenting: inviteCode
            ) { _ in
                Button("Done", role: .cancel) {}
            } message: { code in
                Text("Ask them to install Baseline, sign in, choose \u{201C}Join a household\u{201D} and enter:\n\n\(code)\n\nIt works once and expires in 7 days.")
            }

            Button {
                Task {
                    unsyncedChanges = await appEnvironment.session?.unsyncedChangeCount() ?? 0
                    isConfirmingSignOut = true
                }
            } label: {
                row(title: "Sign out", symbol: "rectangle.portrait.and.arrow.right")
            }
            .disabled(appEnvironment.session == nil)
            .settingsRowChrome()
            .confirmationDialog(
                "Sign out of Baseline?",
                isPresented: $isConfirmingSignOut,
                titleVisibility: .visible
            ) {
                Button("Sign out", role: .destructive) {
                    Task { await appEnvironment.session?.signOut() }
                }
                Button("Stay signed in", role: .cancel) {}
            } message: {
                if unsyncedChanges > 0 {
                    Text("\(unsyncedChanges) change\(unsyncedChanges == 1 ? " hasn't" : "s haven't") reached your household yet and will be lost. Connect to the internet and wait a moment first to keep \(unsyncedChanges == 1 ? "it" : "them").")
                } else {
                    Text("Everything on this phone has synced. Your household's ledger stays safe on the server.")
                }
            }

            Button {
                isShowingTutorial = true
            } label: {
                row(title: "Show the tutorial", symbol: "info.circle.fill")
            }
            .settingsRowChrome()
            .fullScreenCover(isPresented: $isShowingTutorial) {
                TutorialView { isShowingTutorial = false }
            }

            Button {
                tour?.start()
            } label: {
                row(title: "Take the guided tour", symbol: "arrow.right")
            }
            .disabled(tour == nil)
            .settingsRowChrome()

            SettingsFootnote("Everyone in the household sees and edits the same ledger. Changes sync when you're online.")
                .settingsRowChrome()
        } header: {
            SectionHeader(title: appEnvironment.ledger.household?.name ?? "Household")
                .settingsHeaderChrome()
        }
    }

    private func row(title: String, symbol: String) -> some View {
        HStack(spacing: Spacing.m) {
            SymbolBadge(symbolName: symbol)
            Text(title)
                .font(Typography.label)
                .foregroundStyle(Palette.textPrimary)
            Spacer(minLength: Spacing.s)
            if isCreatingInvite && symbol == "person.badge.plus" {
                ProgressView()
            }
        }
        .frame(minHeight: Spacing.rowMinHeight)
        .contentShape(Rectangle())
    }

    private func createInvite() async {
        guard let session = appEnvironment.session else { return }
        isCreatingInvite = true
        defer { isCreatingInvite = false }
        do {
            inviteCode = try await session.makeInviteCode()
            errorMessage = nil
        } catch let error as PostgrestError where error.code == "42501" {
            errorMessage = "Only the person who set up the household can invite people."
        } catch {
            errorMessage = "Couldn't create an invite. You need to be online to invite someone."
        }
    }
}
