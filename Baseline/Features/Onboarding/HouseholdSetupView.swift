import SwiftUI

/// Shown once, after the first sign-in: start a household, or join a family
/// member's with the invite code they created in Settings.
struct HouseholdSetupView: View {

    let session: AppSession

    @State private var householdName = ""
    @State private var inviteCode = ""

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        AppWordmark()
                        Text("Your ledger belongs to a household that your family shares. Start one, or join the one a family member already set up.")
                            .font(Typography.body)
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, Spacing.xl)

                    if let message = session.errorMessage {
                        ErrorBanner(message: message) { session.errorMessage = nil }
                    }

                    SurfaceCard {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            Text("Join a household")
                                .font(Typography.label)
                                .foregroundStyle(Palette.textPrimary)
                            TextField("Invite code", text: $inviteCode)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .textFieldStyle(.roundedBorder)
                            Button("Join") {
                                Task { await session.joinHousehold(code: inviteCode) }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(inviteCode.trimmingCharacters(in: .whitespaces).count < 12)
                        }
                    }

                    SurfaceCard {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            Text("Start a new household")
                                .font(Typography.label)
                                .foregroundStyle(Palette.textPrimary)
                            TextField("Household name, e.g. The Smiths", text: $householdName)
                                .textFieldStyle(.roundedBorder)
                            Button("Create household") {
                                Task {
                                    await session.createHousehold(
                                        named: householdName.trimmingCharacters(in: .whitespaces)
                                    )
                                }
                            }
                            .buttonStyle(QuietButtonStyle())
                            .disabled(householdName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }

                    Button("Sign out") {
                        Task { await session.signOut() }
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                .padding(Spacing.screenMargin)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
        }
        .disabled(session.isWorking)
        .overlay {
            if session.isWorking { ProgressView() }
        }
    }
}
