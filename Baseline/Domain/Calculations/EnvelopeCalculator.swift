import Foundation

/// One spending category's envelope: what there is to spend in it right now.
struct Envelope: Identifiable, Equatable, Sendable {
    let category: CategorySnapshot

    /// Minor units, signed. `nil` until an amount has been set.
    let available: Int?

    /// The day the latest starting amount counts from, `yyyy-MM-dd`.
    let asOf: String?

    let startAmount: Int
    /// Net of money added and taken out since the start.
    let added: Int
    let spent: Int
    let refunded: Int

    /// Entries since the start, newest first, for the envelope's history.
    let history: [EnvelopeEntrySnapshot]

    var id: UUID { category.id }
}

/// Works out envelope balances. Mirrors `web/src/domain/envelopes.ts` exactly,
/// so the phone and the website always show the same figures:
///
///     the latest starting amount
///     + money added or taken out since
///     - reconciled spending in the category dated after the start's day
///     + reconciled refunds in the category dated after that day
enum EnvelopeCalculator {

    /// Whether a category is an envelope: spending categories in use, not the
    /// built-in fallback.
    static func isEnvelope(_ category: CategorySnapshot) -> Bool {
        category.kind != .income && !category.isSystem && !category.isArchived
    }

    /// The calendar day of `date` in `calendar`, as `yyyy-MM-dd`.
    static func day(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func envelope(
        for category: CategorySnapshot,
        entries: [EnvelopeEntrySnapshot],
        transactions: [TransactionSnapshot],
        calendar: Calendar
    ) -> Envelope {
        // Ties (one save, or clocks that agree to the millisecond) are broken
        // the same way on every device: a start before an adjustment, then by id.
        let mine = entries
            .filter { $0.categoryID == category.id }
            .sorted { a, b in
                if a.occurredAt != b.occurredAt { return a.occurredAt < b.occurredAt }
                if a.kind != b.kind { return a.kind == .start }
                return a.id.ledgerText < b.id.ledgerText
            }
        guard let startIndex = mine.lastIndex(where: { $0.kind == .start }),
              let asOf = mine[startIndex].asOf else {
            return Envelope(category: category, available: nil, asOf: nil, startAmount: 0,
                            added: 0, spent: 0, refunded: 0, history: [])
        }

        let start = mine[startIndex]
        let since = Array(mine[(startIndex + 1)...])
        let added = since.reduce(0) { $0 + $1.amountMinorUnits }
        var spent = 0
        var refunded = 0
        for transaction in transactions
        where transaction.categoryID == category.id && transaction.isReconciled
            && day(transaction.date, calendar: calendar) > asOf {
            switch transaction.kind {
            case .expense: spent += transaction.amount.minorUnits
            case .income: refunded += transaction.amount.minorUnits
            case .transferIn, .transferOut: break
            }
        }
        return Envelope(
            category: category,
            available: start.amountMinorUnits + added - spent + refunded,
            asOf: asOf,
            startAmount: start.amountMinorUnits,
            added: added,
            spent: spent,
            refunded: refunded,
            history: ([start] + since).reversed()
        )
    }

    /// Every envelope, in the categories' order.
    static func envelopes(
        categories: [CategorySnapshot],
        entries: [EnvelopeEntrySnapshot],
        transactions: [TransactionSnapshot],
        calendar: Calendar
    ) -> [Envelope] {
        categories.filter(isEnvelope).map {
            envelope(for: $0, entries: entries, transactions: transactions, calendar: calendar)
        }
    }

    /// What there is to spend across every envelope that has an amount.
    static func total(_ envelopes: [Envelope]) -> Int {
        envelopes.reduce(0) { $0 + ($1.available ?? 0) }
    }

    /// Zero-based budgeting: money not yet given a job, net worth minus what is
    /// set aside in envelopes. An overspent envelope counts as nothing set
    /// aside, not as a negative, so the overspending has to be covered from here.
    static func leftToAssign(netWorth: Int, envelopes: [Envelope]) -> Int {
        netWorth - envelopes.reduce(0) { $0 + max($1.available ?? 0, 0) }
    }
}

extension EnvelopeCalculator {

    /// The household's main currency: the first account in use's, so every
    /// screen agrees (the website's `ledgerCurrency`).
    static func householdCurrency(_ accounts: [AccountSnapshot]) -> String {
        (accounts.first { !$0.isArchived } ?? accounts.first)?.currencyCode ?? "USD"
    }

    /// Net worth in one currency, as the Home screen totals it.
    static func netWorth(in currency: String, accounts: [AccountSnapshot], transactions: [TransactionSnapshot]) -> Int {
        AccountBalanceCalculator().combinedTotals(for: accounts, transactions: transactions)[currency]?.minorUnits ?? 0
    }

    /// "Left to put in envelopes" for the household, or `nil` while no
    /// envelope has an amount yet, when there is no budget to compare against.
    static func leftToAssign(
        accounts: [AccountSnapshot],
        categories: [CategorySnapshot],
        entries: [EnvelopeEntrySnapshot],
        transactions: [TransactionSnapshot],
        calendar: Calendar
    ) -> (amount: Int, currency: String)? {
        let list = envelopes(categories: categories, entries: entries, transactions: transactions, calendar: calendar)
        guard list.contains(where: { $0.available != nil }) else { return nil }
        let currency = householdCurrency(accounts)
        let worth = netWorth(in: currency, accounts: accounts, transactions: transactions)
        return (leftToAssign(netWorth: worth, envelopes: list), currency)
    }
}
