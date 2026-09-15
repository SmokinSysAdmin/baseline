import SwiftUI

/// The header above one day's transactions in the ledger: the date on the
/// leading edge, that day's net on the trailing edge.
///
/// ## Why the net is here and not computed in the view
/// `TransactionDaySection` already carries `net`, summed from every row's
/// `signedAmount` by `TransactionGrouper`. Recomputing it here would be a second
/// implementation of the same arithmetic in a layer that has no tests, and the
/// two could disagree.
///
/// ## Why the calendar is injected
/// "Today" and "Yesterday" are calendar questions, and the answer depends on the
/// time zone the user is actually in. The app resolves that once, on
/// `AppEnvironment.calendar`; this view is handed the result rather than reaching
/// for `Calendar.current`, which would quietly disagree with the grouping the
/// sections were built with.
struct DaySectionHeader: View {

    private let day: Date
    private let net: Money
    private let currencyCode: String
    private let balancesHidden: Bool
    private let calendar: Calendar

    init(
        day: Date,
        net: Money,
        currencyCode: String,
        balancesHidden: Bool,
        calendar: Calendar
    ) {
        self.day = day
        self.net = net
        self.currencyCode = currencyCode
        self.balancesHidden = balancesHidden
        self.calendar = calendar
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Text(dayLabel)
                .font(Typography.caption)
                .foregroundStyle(Palette.textSecondary)

            Spacer(minLength: Spacing.s)

            ShieldedAmountLabel(
                text: LedgerStyle.netText(net, currencyCode: currencyCode),
                isShielded: balancesHidden,
                tone: LedgerStyle.netTone(for: net),
                emphasis: .caption
            )
        }
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    /// `Date.formatted(date:time:)` rather than a hand-built `DateFormatter` or a
    /// `Date.FormatStyle` chain: it is localized, it needs no stored formatter to
    /// keep alive, and "14 Mar 2025" is exactly the density a section header
    /// wants. The two relative labels are worth the special case because the top
    /// of this list is almost always today.
    private var dayLabel: String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .abbreviated, time: .omitted)
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        DaySectionHeader(
            day: Date(),
            net: Money(minorUnits: -5_525),
            currencyCode: "USD",
            balancesHidden: false,
            calendar: PreviewSupport.environment.calendar
        )
        DaySectionHeader(
            day: Date(timeIntervalSinceNow: -172_800),
            net: Money(minorUnits: 412_000),
            currencyCode: "USD",
            balancesHidden: false,
            calendar: PreviewSupport.environment.calendar
        )
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
