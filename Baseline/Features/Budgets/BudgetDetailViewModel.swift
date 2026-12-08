import Foundation
import Observation

/// One line of a budget's detail screen: the calculated line, plus whether another
/// budget is watching the same category this month.
///
/// `BudgetLine` is a domain value with no identity of its own, so the wrapper
/// supplies one from the category it tracks — which is unique within a budget,
/// because `BudgetService.setLimit` upserts rather than inserting a second limit
/// for a category that already has one.
struct BudgetDetailRow: Identifiable, Equatable {

    /// The line exactly as `BudgetProgressCalculator` produced it. Nothing is
    /// rounded, clamped or re-derived on the way through.
    let line: BudgetLine

    /// `true` when at least one *other* budget active in this month also limits
    /// this category, so the row can carry a quiet marker.
    let isSharedWithAnotherBudget: Bool

    var id: UUID { line.categoryID }
}

/// One category this budget shares with other budgets active in the same month.
struct BudgetOverlap: Equatable {

    /// The shared category's display name.
    let categoryName: String

    /// The names of the other budgets that also limit it, alphabetically.
    let otherBudgetNames: [String]
}

/// The state behind one budget's detail screen: its report for the month on
/// screen, the per-category rows, and the overlap note.
///
/// ## Why the whole budget list is handed over, not just one budget
/// The screen needs two different answers. The obvious one is "how is *this*
/// budget doing", which needs one `BudgetSnapshot`. The second is "is any of these
/// categories also being counted by another budget this month", which cannot be
/// answered from one budget alone. Taking the full list once means both answers
/// come from the same snapshot of the store, so the note can never disagree with
/// the rows it is printed under.
///
/// ## The overlap is information, not an error
/// Two active budgets may both limit Groceries, and a grocery entry then counts in
/// full toward both. That is the deliberate Phase 1 policy documented on
/// `BudgetProgressCalculator.counts(transaction:towardBudget:month:calendar:)`: a
/// budget is an independent *view* over one shared ledger, not a claim that removes
/// a transaction from other views. So this type surfaces the overlap as a plain
/// statement of fact — nothing here tries to deduplicate the spend, and nothing
/// presents it as a problem to fix.
@Observable
@MainActor
final class BudgetDetailViewModel {

    /// The budget this screen was opened for. Carried as an id, never as a
    /// snapshot, so a budget deleted underneath the screen resolves to "no longer
    /// here" instead of a stale copy.
    let budgetID: UUID

    /// Every budget, so overlaps can be computed. Set by the view's `@Query`.
    private(set) var budgets: [BudgetSnapshot] = []

    /// The whole ledger. The calculator narrows it to the month itself.
    private(set) var transactions: [TransactionSnapshot] = []

    /// The month on screen. Moved only by ``showPreviousMonth()`` and
    /// ``showNextMonth()``; see ``BudgetListViewModel`` for why a refresh never
    /// re-derives it from "now".
    private(set) var month: MonthKey

    /// Text for an ``ErrorBanner``, or `nil`.
    private(set) var errorMessage: String?

    private let calculator = BudgetProgressCalculator()
    private var calendar: Calendar

    /// - Parameters:
    ///   - budgetID: The budget to report on.
    ///   - month: The month to open on. Defaulted from `referenceDate` by the
    ///     convenience initializer below; required here so a test never depends on
    ///     the day it runs.
    ///   - calendar: The calendar month boundaries are computed in. Replaced on
    ///     every `replaceSnapshots` call by the environment's own.
    init(budgetID: UUID, month: MonthKey, calendar: Calendar = .current) {
        self.budgetID = budgetID
        self.month = month
        self.calendar = calendar
    }

    /// Opens on the month containing `referenceDate`.
    ///
    /// Defaulted so a view can build this in a `@State` initializer, which cannot
    /// read the environment — the same reason ``BudgetListViewModel`` takes a
    /// defaulted reference date.
    convenience init(budgetID: UUID, referenceDate: Date = Date(), calendar: Calendar = .current) {
        self.init(
            budgetID: budgetID,
            month: MonthKey(date: referenceDate, calendar: calendar),
            calendar: calendar
        )
    }

    // MARK: - Derived state

    /// This screen's budget, or `nil` once it has been deleted.
    var budget: BudgetSnapshot? {
        budgets.first { $0.id == budgetID }
    }

    /// The report for ``month``, or `nil` when the budget does not apply to it.
    ///
    /// The `nil` is passed straight through rather than being replaced with a
    /// zeroed report, because those two states mean different things and the screen
    /// says different things about them — see ``isInactiveThisMonth``.
    var report: BudgetReport? {
        guard let budget else { return nil }
        return calculator.report(
            for: budget,
            month: month,
            transactions: transactions,
            calendar: calendar
        )
    }

    /// One row per category limit, in the calculator's order (`sortIndex`
    /// ascending, then category name). Empty when the budget does not apply to the
    /// month, which the screen renders as an explanation rather than as a
    /// suspiciously blank list.
    var rows: [BudgetDetailRow] {
        let shared = sharedCategoryIDs
        return (report?.lines ?? []).map { line in
            BudgetDetailRow(
                line: line,
                isSharedWithAnotherBudget: shared.contains(line.categoryID)
            )
        }
    }

    /// `true` when the budget exists but does not cover the month on screen.
    var isInactiveThisMonth: Bool {
        budget != nil && report == nil
    }

    /// `true` when the budget is gone — deleted on another screen, or by this one.
    var isMissing: Bool { budget == nil }

    /// The budget's name, or a neutral stand-in once it is gone.
    var budgetName: String { budget?.name ?? "Budget" }

    /// Spend against the overall limit, in `0...` and above `1` once overspent.
    ///
    /// Exactly `0` when there is no limit to measure against, including a limit of
    /// zero: `Money.fraction(of:)` guards that case and returns `0` rather than a
    /// `NaN`, which is why this is a plain `Double` and why no meter on this screen
    /// can be handed a non-finite value.
    var overallFraction: Double {
        guard let report, let limit = report.totalLimit else { return 0 }
        return report.totalSpent.fraction(of: limit)
    }

    /// The worst state among the lines, for the header ring's colour.
    var overallState: BudgetLineState { report?.overallState ?? .under }

    /// Categories this budget shares with another budget active in the same month.
    var overlaps: [BudgetOverlap] {
        guard let report else { return [] }
        let others = otherActiveBudgets
        return report.lines.compactMap { line -> BudgetOverlap? in
            let names = others
                .filter { other in other.limits.contains { $0.categoryID == line.categoryID } }
                .map(\.name)
                .sorted()
            guard !names.isEmpty else { return nil }
            return BudgetOverlap(categoryName: line.categoryName, otherBudgetNames: names)
        }
    }

    /// A sentence explaining the overlap, or `nil` when there is none.
    ///
    /// Written as a fact about how budgets work, with no verb that suggests the
    /// user should do something about it: the counting is intended, and a note that
    /// reads like a warning would push people to delete a budget they wanted.
    var overlapNote: String? {
        let overlaps = overlaps
        guard !overlaps.isEmpty else { return nil }

        let categoryNames = Self.list(overlaps.map(\.categoryName))
        let budgetNames = Self.list(Array(Set(overlaps.flatMap(\.otherBudgetNames))).sorted())
        let subject = overlaps.count == 1 ? "is" : "are"
        return "\(categoryNames) \(subject) also limited by \(budgetNames) this month. "
            + "Each entry counts toward every budget that watches it — nothing is charged twice, "
            + "each budget is just its own view of the same ledger."
    }

    /// The currency every figure on this screen is printed in; see
    /// ``BudgetListViewModel/displayCurrencyCode`` for why it comes from the ledger.
    var displayCurrencyCode: String {
        transactions.first?.currencyCode ?? "USD"
    }

    // MARK: - Month navigation

    func showPreviousMonth() { month = month.previous }

    func showNextMonth() { month = month.next }

    // MARK: - Input

    /// Replaces the budgets, the ledger, and the calendar. Cheap and idempotent.
    func replaceSnapshots(
        budgets: [BudgetSnapshot],
        transactions: [TransactionSnapshot],
        calendar: Calendar
    ) {
        self.budgets = budgets
        self.transactions = transactions
        self.calendar = calendar
    }

    // MARK: - Actions

    /// Deletes this budget. The caller dismisses on `true`.
    func delete(using service: BudgetService) async -> Bool {
        do {
            try await service.delete(budgetID)
            errorMessage = nil
            return true
        } catch {
            if let serviceError = error as? ServiceError {
                errorMessage = serviceError.message
            } else {
                errorMessage = "Couldn't delete that budget. Please try again."
            }
            return false
        }
    }

    /// Pauses this budget, which takes it out of every month until it is
    /// resumed from the budgets list. The caller dismisses on `true`.
    func pause(using service: BudgetService) async -> Bool {
        do {
            try await service.setActive(budgetID, isActive: false)
            errorMessage = nil
            return true
        } catch {
            errorMessage = (error as? ServiceError)?.message ?? "Couldn't pause that budget. Please try again."
            return false
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Private

    /// Every other budget that applies to this month. Switched-off budgets are
    /// excluded by `isActive(in:)`, so a paused budget never produces a note.
    private var otherActiveBudgets: [BudgetSnapshot] {
        budgets.filter { $0.id != budgetID && $0.isActive(in: month) }
    }

    private var sharedCategoryIDs: Set<UUID> {
        Set(overlapCategoryIDs)
    }

    /// The category ids another active budget also limits. Kept separate from
    /// ``overlaps`` so the row marker does not have to build the note's strings.
    private var overlapCategoryIDs: [UUID] {
        let others = otherActiveBudgets
        guard !others.isEmpty else { return [] }
        let limited = Set(others.flatMap { $0.limits.compactMap(\.categoryID) })
        return (report?.lines ?? []).map(\.categoryID).filter { limited.contains($0) }
    }

    /// Joins names the way a sentence does: `"a"`, `"a and b"`, `"a, b and c"`.
    ///
    /// Hand-rolled rather than `ListFormatter`, which is deprecated, or
    /// `formatted(.list(type:))`, which needs a locale decision this note is not
    /// the place to make.
    private static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default:
            let head = names.dropLast().joined(separator: ", ")
            return "\(head) and \(names[names.count - 1])"
        }
    }
}
