import SwiftUI

/// One recurring rule as a screen needs it: the rule itself, when it is next owed a
/// posting, and the labels for the account and category it points at.
///
/// ## Why the labels are carried rather than looked up
/// `RecurringRuleSnapshot` keeps only ids for its account and category — unlike
/// `TransactionSnapshot`, which is denormalized — so something has to resolve them.
/// Doing it once per screen in a view model beats doing it per row: a row that looked
/// up its own category would need the whole category list, and a row that held a
/// repository could not be previewed from plain values.
///
/// ## Why `nextDueDate` is carried and not computed
/// The authority on "when is this next due" is
/// `RecurrenceScheduler.nextDueDate(rule:calendar:)`, which needs a calendar. The
/// record's own `nextDueDate` column is a cache that nothing guarantees is current —
/// see `RecurringRuleMapper`'s doc comment — which is why the snapshot does not carry
/// it and why every screen recomputes it instead.
struct RecurringEntry: Identifiable, Equatable {

    /// The rule, as the store has it.
    let rule: RecurringRuleSnapshot

    /// The next occurrence still owed a posting, or `nil` when the rule is paused or
    /// has run past its end date.
    let nextDueDate: Date?

    let categoryName: String
    let symbolName: String
    let colorHex: String
    let accountName: String

    /// The currency this rule posts in — the account's, since that is what a posted
    /// occurrence is denominated in. Carried per entry rather than per screen because
    /// two rules can legitimately draw on accounts in different currencies, and Phase 1
    /// has no rate to reconcile them with.
    let currencyCode: String

    var id: UUID { rule.id }
}

/// Presentation helpers shared by the recurring screens and the home screen's upcoming
/// strip.
enum RecurringStyle {

    /// How far ahead counts as "due soon". A week: long enough that a user opening the
    /// app on a Monday sees the bill landing on Friday, short enough that the group
    /// does not become the whole list.
    static let dueSoonWindowDays = 7

    /// When this rule next posts, in plain language.
    ///
    /// Relative phrasing only inside a few days either side of today, because that is
    /// where it helps: "in 3 days" is easier to act on than a date, while "in 47 days"
    /// is harder than "12 May". Past due dates are counted in days too, since a bill
    /// that is four days late is a different situation from one that is four months
    /// late and the sentence should say so.
    static func dueLabel(for dueDate: Date?, now: Date, calendar: Calendar) -> String {
        guard let dueDate else { return "Not scheduled" }

        let today = calendar.normalizedDayStart(for: now)
        let due = calendar.normalizedDayStart(for: dueDate)
        let days = calendar.dateComponents([.day], from: today, to: due).day ?? 0

        if days < -1 {
            return "Overdue by \(-days) days"
        }
        switch days {
        case -1: return "Overdue by a day"
        case 0: return "Due today"
        case 1: return "Due tomorrow"
        case 2..<dueSoonWindowDays: return "Due in \(days) days"
        default: return "Due \(dueDate.formatted(.dateTime.day().month(.abbreviated)))"
        }
    }

    /// The tone the due label is drawn in: red once it is late, amber inside the
    /// due-soon window, quiet after that.
    static func dueTone(for dueDate: Date?, now: Date, calendar: Calendar) -> AmountTone {
        guard let dueDate else { return .muted }
        let today = calendar.normalizedDayStart(for: now)
        let due = calendar.normalizedDayStart(for: dueDate)
        if due < today { return .negative }
        let days = calendar.dateComponents([.day], from: today, to: due).day ?? 0
        return days < dueSoonWindowDays ? .caution : .muted
    }

    /// A one-line description of what the rule does: how often, from which account,
    /// against which category.
    static func cadenceDetail(for entry: RecurringEntry) -> String {
        [entry.rule.cadence.displayName, entry.categoryName, entry.accountName]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// One recurring rule, as it appears in a list of what is coming up.
///
/// The Post button is optional: the recurring screen offers it, and the home screen's
/// preview strip does not — one-tap posting from a summary card is too easy to hit by
/// accident, and the screen that owns the rules is one tap away.
struct UpcomingRow: View {

    private let entry: RecurringEntry
    private let balancesHidden: Bool
    private let now: Date
    private let calendar: Calendar
    private let onPost: (() -> Void)?

    /// - Parameters:
    ///   - entry: The rule, its resolved labels and its currency.
    ///   - balancesHidden: Privacy mode, passed in rather than read from the
    ///     environment so the row previews from plain values.
    ///   - now: The instant "due today" is measured against, injected so a preview or
    ///     test never depends on the day it runs.
    ///   - calendar: The calendar day boundaries are measured in.
    ///   - onPost: Posts the next occurrence, or `nil` to offer no button at all.
    init(
        entry: RecurringEntry,
        balancesHidden: Bool,
        now: Date,
        calendar: Calendar,
        onPost: (() -> Void)? = nil
    ) {
        self.entry = entry
        self.balancesHidden = balancesHidden
        self.now = now
        self.calendar = calendar
        self.onPost = onPost
    }

    var body: some View {
        HStack(spacing: Spacing.m) {
            SymbolBadge(
                symbolName: entry.symbolName,
                tint: LedgerStyle.tint(forHex: entry.colorHex)
            )

            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text(entry.rule.name)
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)

                Text(RecurringStyle.cadenceDetail(for: entry))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)

                // A due date is not an amount, so this is a plain `Text` taking only
                // the tone's colour — `AmountLabel` would monospace it and align it
                // trailing, both of which are wrong for a sentence.
                Text(RecurringStyle.dueLabel(for: entry.nextDueDate, now: now, calendar: calendar))
                    .font(Typography.caption)
                    .foregroundStyle(
                        RecurringStyle.dueTone(for: entry.nextDueDate, now: now, calendar: calendar).color
                    )
            }

            Spacer(minLength: Spacing.s)

            VStack(alignment: .trailing, spacing: Spacing.xs) {
                ShieldedAmountLabel(
                    text: LedgerStyle.amountText(
                        entry.rule.amount,
                        kind: entry.rule.kind,
                        currencyCode: entry.currencyCode
                    ),
                    isShielded: balancesHidden,
                    tone: LedgerStyle.tone(for: entry.rule.kind),
                    emphasis: .row
                )

                if let onPost {
                    Button("Post", action: onPost)
                        .buttonStyle(QuietButtonStyle(prominence: .tinted))
                        // Nothing to post when the rule is paused or finished, and the
                        // button says so by being unavailable rather than by failing.
                        .disabled(entry.nextDueDate == nil)
                        .accessibilityLabel("Post \(entry.rule.name) now")
                }
            }
        }
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: Spacing.rowMinHeight)
        .contentShape(Rectangle())
    }
}

#Preview {
    let calendar = Calendar.baselineUTC
    let today = calendar.normalizedDayStart(for: Date())

    VStack(spacing: Spacing.m) {
        UpcomingRow(
            entry: RecurringEntry(
                rule: RecurringRuleSnapshot(
                    name: "Rent",
                    amount: Money(minorUnits: 145_000),
                    kind: .expense,
                    cadence: .monthly,
                    anchorDate: today
                ),
                nextDueDate: calendar.date(byAdding: .day, value: -3, to: today),
                categoryName: "Housing",
                symbolName: "house.fill",
                colorHex: "#166E74",
                accountName: "Everyday",
                currencyCode: "USD"
            ),
            balancesHidden: false,
            now: today,
            calendar: calendar,
            onPost: { }
        )

        UpcomingRow(
            entry: RecurringEntry(
                rule: RecurringRuleSnapshot(
                    name: "Paycheck",
                    amount: Money(minorUnits: 412_000),
                    kind: .income,
                    cadence: .biweekly,
                    anchorDate: today,
                    autoPost: true
                ),
                nextDueDate: calendar.date(byAdding: .day, value: 4, to: today),
                categoryName: "Salary",
                symbolName: "briefcase.fill",
                colorHex: "",
                accountName: "Everyday",
                currencyCode: "USD"
            ),
            balancesHidden: false,
            now: today,
            calendar: calendar
        )
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
