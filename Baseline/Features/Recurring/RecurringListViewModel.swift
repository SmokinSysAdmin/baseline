import Foundation
import Observation

/// The three answers a recurring list has to give, plus one for the rules that are not
/// running at all.
///
/// Grouping rather than a flat list sorted by date, because the action a user takes
/// differs by group: overdue rules need posting now, due-soon rules need to be known
/// about, later ones need nothing. A flat list makes the reader do that triage.
enum RecurringDueGroup: String, CaseIterable, Identifiable {

    /// Owed a posting before today.
    case overdue

    /// Due today or inside the next ``RecurringStyle/dueSoonWindowDays`` days.
    case dueSoon

    /// Due after that.
    case later

    /// Paused by the user, or past its end date, so nothing is owed.
    case dormant

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overdue: return "Overdue"
        case .dueSoon: return "Due soon"
        case .later: return "Later"
        case .dormant: return "Paused and finished"
        }
    }

    var subtitle: String? {
        switch self {
        case .overdue: return "Waiting to be posted"
        case .dueSoon: return "Within the next week"
        case .later: return nil
        case .dormant: return "Nothing is owed while a rule is off"
        }
    }
}

/// The recurring screen's state: every rule, grouped by when it is next owed a posting.
///
/// ## What it owns and what it does not
/// Derivation, not fetching — the rules arrive from the view's `@Query`, so a rule
/// posted, paused or deleted reaches this screen because SwiftData re-ran the query. The
/// account and category *labels* do come from repositories here, because
/// `RecurringRuleSnapshot` carries only ids; see ``RecurringEntry``.
///
/// ## Posting is always the user's call on this screen
/// ``post(_:using:)`` calls `RecurringPostingService.postSingle`, which ignores the
/// rule's `autoPost` flag — the tap *is* the authorisation. That is deliberately the
/// only way a rule posts from here: automatic posting happens once per foreground, from
/// the root view, and only for rules the user has opted in.
@Observable
@MainActor
final class RecurringListViewModel {

    /// Every rule, paused ones included.
    private(set) var rules: [RecurringRuleSnapshot] = []

    /// Accounts and categories, for the labels and currency each row shows. Both use
    /// `all()` rather than the unarchived sets: a rule can outlive the archiving of the
    /// account it draws on, and its row must still name it.
    private(set) var accounts: [AccountSnapshot] = []
    private(set) var categories: [CategorySnapshot] = []

    /// Text for an ``ErrorBanner``: a failed post, pause or delete.
    private(set) var errorMessage: String?

    /// A short confirmation after a post — including the "nothing was due" case, which
    /// is a perfectly ordinary outcome and not an error.
    private(set) var statusMessage: String?

    /// The instant "overdue" and "due soon" are measured against.
    private(set) var now: Date

    private var calendar: Calendar
    private let scheduler = RecurrenceScheduler()

    init(referenceDate: Date = Date(), calendar: Calendar = .current) {
        self.now = referenceDate
        self.calendar = calendar
    }

    // MARK: - Derived state

    /// Every rule as a row, soonest due first, with unscheduled rules last.
    ///
    /// The due date is recomputed by `RecurrenceScheduler` rather than read from the
    /// record's cached column, which `RecurringRuleMapper` documents as
    /// non-authoritative: a stale cache here would put a bill in the wrong group, and
    /// the whole screen is the grouping.
    var entries: [RecurringEntry] {
        rules
            .map { rule in
                let category = categories.first { $0.id == rule.categoryID }
                let account = accounts.first { $0.id == rule.accountID }
                return RecurringEntry(
                    rule: rule,
                    nextDueDate: scheduler.nextDueDate(rule: rule, calendar: calendar),
                    categoryName: category?.name ?? "Uncategorized",
                    symbolName: category?.symbolName ?? "",
                    colorHex: category?.colorHex ?? "",
                    accountName: account?.name ?? "Unassigned",
                    currencyCode: account?.currencyCode ?? "USD"
                )
            }
            .sorted(by: Self.ordering)
    }

    /// The rows in one group, in the same order as ``entries``.
    func entries(in group: RecurringDueGroup) -> [RecurringEntry] {
        entries.filter { self.group(for: $0) == group }
    }

    /// Only the groups that have something in them, so the screen never shows an empty
    /// heading.
    var populatedGroups: [RecurringDueGroup] {
        RecurringDueGroup.allCases.filter { !entries(in: $0).isEmpty }
    }

    /// `true` when the user has never created a rule — the first-run state.
    var hasNoRules: Bool { rules.isEmpty }

    /// How many rules post by themselves. Stated on the screen so the setting is never
    /// a surprise: a user who has opted none in should be able to see that.
    var autoPostingRuleCount: Int {
        rules.filter { $0.isActive && $0.autoPost }.count
    }

    /// Which group a row belongs in.
    ///
    /// A `nil` due date is `.dormant` rather than `.overdue`: the scheduler returns
    /// `nil` for a paused rule and for one that has run past its end date, and neither
    /// is late — nothing is owed at all.
    func group(for entry: RecurringEntry) -> RecurringDueGroup {
        guard let due = entry.nextDueDate else { return .dormant }
        let today = calendar.normalizedDayStart(for: now)
        let dueDay = calendar.normalizedDayStart(for: due)
        if dueDay < today { return .overdue }
        let days = calendar.dateComponents([.day], from: today, to: dueDay).day ?? 0
        return days < RecurringStyle.dueSoonWindowDays ? .dueSoon : .later
    }

    // MARK: - Input

    /// Replaces the rules, the instant they are measured against, and the calendar.
    ///
    /// `now` is refreshed on every pass rather than captured once at init, so a screen
    /// left open overnight regroups a bill that became due at midnight.
    func replaceSnapshots(_ rules: [RecurringRuleSnapshot], now: Date, calendar: Calendar) {
        self.rules = rules
        self.now = now
        self.calendar = calendar
    }

    /// Loads the labels each row needs.
    func loadReferenceData(accounts: any AccountRepository, categories: any CategoryRepository) {
        do {
            self.accounts = try accounts.all()
            self.categories = try categories.all()
        } catch {
            errorMessage = "Couldn't load your accounts and categories. Some rows may be missing their labels."
        }
    }

    // MARK: - Actions

    /// Posts the rule's next outstanding occurrence.
    ///
    /// `postSingle` returns how many transactions it inserted, so "nothing was due" is
    /// distinguishable from "posted" without a second query — and it is reported as a
    /// plain status, because tapping Post on a rule that is already up to date is a
    /// reasonable thing to do and not a failure.
    func post(_ id: UUID, using service: RecurringPostingService, asOf: Date = Date()) {
        let name = rules.first { $0.id == id }?.name ?? "That item"
        do {
            let posted = try service.postSingle(ruleID: id, asOf: asOf, calendar: calendar)
            statusMessage = posted > 0
                ? "Posted \(name) to your ledger."
                : "\(name) has nothing due yet — nothing was added."
            errorMessage = nil
        } catch {
            report(error, fallback: "Couldn't post that item. Please try again.")
        }
    }

    /// Pauses or resumes a rule. A paused rule produces no due occurrences at all, so
    /// it stops posting without losing its history or its settings.
    func setActive(_ id: UUID, isActive: Bool, using writer: RecurringRuleWriter) {
        perform(fallback: "Couldn't change that item. Please try again.") {
            try writer.setActive(id, isActive: isActive, calendar: calendar)
        }
    }

    /// Deletes a rule.
    ///
    /// Transactions it already posted are untouched: they reference their origin rule
    /// through a plain `UUID?`, with no relationship to cascade or nullify, which is the
    /// guarantee `RecurringRuleRecord` gets by not modelling that edge at all.
    func delete(_ id: UUID, using writer: RecurringRuleWriter) {
        perform(fallback: "Couldn't delete that item. Please try again.") {
            try writer.delete(id)
        }
    }

    func dismissError() { errorMessage = nil }

    func dismissStatus() { statusMessage = nil }

    // MARK: - Private

    /// Soonest first; unscheduled rules last; ties broken by name so the order never
    /// reshuffles between renders.
    private static func ordering(_ lhs: RecurringEntry, _ rhs: RecurringEntry) -> Bool {
        let left = lhs.nextDueDate ?? .distantFuture
        let right = rhs.nextDueDate ?? .distantFuture
        if left != right { return left < right }
        return lhs.rule.name < rhs.rule.name
    }

    private func perform(fallback: String, _ work: () throws -> Void) {
        do {
            try work()
            errorMessage = nil
        } catch {
            report(error, fallback: fallback)
        }
    }

    private func report(_ error: Error, fallback: String) {
        if let serviceError = error as? ServiceError {
            errorMessage = serviceError.message
        } else {
            errorMessage = fallback
        }
    }
}
