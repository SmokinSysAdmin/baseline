import SwiftUI

/// The answer to "where is my money data, actually?", in plain sentences.
///
/// ## Why the copy is this careful
///
/// Everything on this screen is a claim about how the app handles personal financial
/// records, and `Baseline/Resources/PrivacyInfo.xcprivacy` is the machine-readable
/// version of the same claim: `NSPrivacyTracking` is `false`, `NSPrivacyTrackingDomains`
/// and `NSPrivacyCollectedDataTypes` are both empty, and the only accessed API
/// category declared is `UserDefaults` with reason `CA92.1`. Those two documents have
/// to agree — an App Review rejection is the *cheap* outcome of their disagreeing.
///
/// So this screen says only what the manifest already says: nothing is collected,
/// nothing is tracked, nothing leaves the device.
///
/// It deliberately does **not** claim the store is encrypted, that anything is backed
/// up, or that data can be deleted on request. The first two would be claims about
/// iOS behaviour this app neither configures nor verifies, and the third implies a
/// support channel and a server-side policy — there is no backend, no contact address
/// and no privacy-policy URL anywhere in this project, which is also why there are no
/// Contact, Rate or Privacy-policy rows below. A row that opens nothing is worse than
/// an absent row.
///
/// ## Why the last card is the limitation
///
/// A privacy screen that is all reassurance reads as marketing. The honest cost of
/// keeping everything local is that there is no way to move a ledger to a new phone
/// yet, and a user deserves to learn that here rather than when they upgrade.
struct AboutView: View {

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    leadCard
                    facts
                    limitationCard
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
            }
        }
        .navigationTitle("Where your data lives")
    }

    // MARK: - Lead

    private var leadCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                SymbolBadge(symbolName: "lock.fill", size: .large)

                Text("It stays on this device")
                    .font(Typography.titleL)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Every entry, budget, account and category you create is written to this device and read back from it. Nothing you record is sent anywhere.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Facts

    private var facts: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SectionHeader(title: "What that means")

            fact(
                symbolName: "info.circle.fill",
                title: "No account to create",
                detail: "There is no sign-in, no profile and no password to forget. Baseline has never asked for an email address because it has nowhere to send one."
            )

            fact(
                symbolName: "arrow.triangle.2.circlepath",
                title: "No server to sign in to",
                detail: "Baseline has no backend of any kind. Recurring items are worked out on this device, on the day they come due."
            )

            fact(
                symbolName: "eye.slash.fill",
                title: "No analytics, no tracking",
                detail: "Nothing you tap is measured and no identifier is shared with anyone. There is no third-party analytics or advertising code in this app doing it quietly either."
            )
        }
    }

    /// One statement, as a badge and two lines.
    ///
    /// `.accessibilityElement(children: .combine)` because the title and the detail
    /// are one sentence split across two type sizes: read separately, VoiceOver stops
    /// on "No server to sign in to" as if it were a control.
    private func fact(symbolName: String, title: String, detail: String) -> some View {
        SurfaceCard {
            HStack(alignment: .top, spacing: Spacing.m) {
                SymbolBadge(symbolName: symbolName, size: .small)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(title)
                        .font(Typography.label)
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - The other half of the trade

    private var limitationCard: some View {
        SurfaceCard(accented: true) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("The trade")
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                Text("Because nothing is ever sent anywhere, there is nothing to recover from anywhere either. Moving your ledger to another device isn't something this version can do yet.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
    .preferredColorScheme(.dark)
}
