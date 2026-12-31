import SwiftUI

/// The answer to "where is my money data, actually?", in plain sentences.
///
/// ## Why the copy is this careful
///
/// Everything on this screen is a claim about how the app handles personal
/// financial records, and `Baseline/Resources/PrivacyInfo.xcprivacy` is the
/// machine-readable version of the same claim. The two have to agree.
///
/// Since Phase 2 the ledger is shared with the household through Supabase
/// (database and sign-in) and PowerSync (sync). The screen says so plainly, and
/// says what protects it: Row Level Security in the database, which lets a
/// signed-in user read and change only their own household's rows.
///
/// It deliberately does **not** claim encryption at rest or that data can be
/// deleted on request. The first is a property of the hosting providers this app
/// neither configures nor verifies; the second implies a support channel and a
/// policy that do not exist yet.
///
/// ## Why the last card is the limitation
///
/// A privacy screen that is all reassurance reads as marketing. The honest cost
/// of syncing is that the ledger now lives on servers run by those providers, and
/// that edits made offline exist only on the phone until it reconnects.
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

                Text("Shared with your household, and no one else")
                    .font(Typography.titleL)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Your ledger is kept in your household's database and copied onto each family member's phone, so everyone sees the same numbers and the app works offline. Only people who have joined your household can read or change it; the database itself enforces that.")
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
                title: "Sign-in you already have",
                detail: "You sign in with Apple, Google or your email. Baseline never sees a password; sign-in is handled by Supabase, an established authentication service."
            )

            fact(
                symbolName: "arrow.triangle.2.circlepath",
                title: "Syncs when you're online",
                detail: "Changes you make offline are kept on this phone and sent the next time it connects. Everything travels over encrypted connections."
            )

            fact(
                symbolName: "eye.slash.fill",
                title: "No analytics, no tracking",
                detail: "Nothing you tap is measured and no identifier is shared with anyone. There is no third-party analytics or advertising code in this app doing it quietly either."
            )

            fact(
                symbolName: "lock.fill",
                title: "A new phone gets it all back",
                detail: "If this iPhone is lost or replaced, sign in on the new one and your household's ledger syncs down again."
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
                Text("Where it is stored")
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                Text("Your ledger is stored on servers run by Supabase and PowerSync on Baseline's behalf. Anything entered while offline exists only on this phone until it reconnects, so signing out or losing the phone before then loses those changes.")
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
