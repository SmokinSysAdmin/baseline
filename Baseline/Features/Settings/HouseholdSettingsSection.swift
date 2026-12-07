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

    @State private var inviteCode: String?
    @State private var isCreatingInvite = false
    @State private var isConfirmingSignOut = false
    @State private var errorMessage: String?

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
            .disabled(isCreatingInvite || appEnvironment.session == nil)
            .settingsRowChrome()

            Button {
                isConfirmingSignOut = true
            } label: {
                row(title: "Sign out", symbol: "rectangle.portrait.and.arrow.right")
            }
            .disabled(appEnvironment.session == nil)
            .settingsRowChrome()

            SettingsFootnote("Everyone in the household sees and edits the same ledger. Changes sync when you're online.")
                .settingsRowChrome()
        } header: {
            SectionHeader(title: appEnvironment.ledger.household?.name ?? "Household")
                .settingsHeaderChrome()
        }
        .alert(
            "Invite code",
            isPresented: Binding(get: { inviteCode != nil }, set: { if !$0 { inviteCode = nil } }),
            presenting: inviteCode
        ) { _ in
            Button("Done", role: .cancel) {}
        } message: { code in
            Text("Ask them to install Baseline, sign in, choose \u{201C}Join a household\u{201D} and enter:\n\n\(code)\n\nIt works once and expires in 7 days.")
        }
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
            Text("The household's data stays safe on the server. Changes not yet synced from this phone will be lost.")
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
        } catch {
            errorMessage = "Couldn't create an invite. You need to be online to invite someone."
        }
    }
}
