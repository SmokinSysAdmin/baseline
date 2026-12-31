import SwiftUI

/// "Left to put in envelopes": net worth minus what the envelopes hold, the
/// zero-based budgeting figure. The aim is to bring it to zero. Shown on Home
/// under net worth and at the top of the Envelopes tab, as on the website.
struct LeftToAssignCard: View {

    let amount: Int
    let currencyCode: String
    let balancesHidden: Bool
    /// Explains how the figure is worked out, for the Envelopes tab.
    var detailed = false

    var body: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Left to put in envelopes")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)

                ShieldedAmountLabel(
                    text: EnvelopeStyle.text(amount, currencyCode: currencyCode),
                    isShielded: balancesHidden,
                    tone: EnvelopeStyle.tone(amount),
                    emphasis: .row
                )

                Text(message)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var message: String {
        let headline: String
        if amount == 0 {
            headline = "Every dollar has a job."
        } else if amount > 0 {
            headline = "Put this into envelopes to give it a job."
        } else {
            headline = "Your envelopes hold more than you have. Take some out, or cover overspending, to bring this to zero."
        }
        guard detailed else { return headline }
        return headline + " It's your net worth minus what your envelopes hold; an overspent envelope counts as "
            + "nothing set aside. Spending that isn't reconciled yet lowers it until you reconcile it."
    }
}
