import Foundation
import Observation

/// The state behind the budget editor: the budget's own fields, plus the
/// per-category limits the user has configured so far.
///
/// ## Why the limits live here as an ordered list of fields
/// `BudgetService` manages limits one row at a time through `setLimit`/`removeLimit`
/// — deliberately, so saving a budget's name can never destroy its amounts. The editor
/// still needs one in-memory view of "every limit configured so far" to validate as a
/// whole (at least one, no duplicates, none negative), which is what
/// `BudgetDraft.limits` is for. So this type keeps the order and a ``MoneyFieldText``
/// per category, drafts them for the validator, then turns each into its own call.
///
/// It deliberately cannot reorder existing limits: `setLimit` assigns `sortIndex` on
/// creation and only updates the amount after, and faking a reorder would mean
/// deleting and re-inserting rows — churning the identities the detail screen
/// animates on.
@Observable
@MainActor
final class BudgetEditorViewModel {

    enum Intent: Equatable {
        case create
        case edit(UUID)
    }

    // MARK: - Editable fields

    /// Trimmed when the draft is assembled, not as the user types — trimming
    /// mid-typing eats the space before a second word.
    var name: String

    /// The first month this budget applies to. Stepped with `MonthKey.previous` /
    /// `.next`, never rebuilt with `MonthKey(year:month:)` — that clamps instead of
    /// rolling a year over.
    var startMonth: MonthKey

    /// The last month it applies to, or `nil` to run indefinitely.
    var endMonth: MonthKey?

    /// Whether the limits re-apply every month from ``startMonth`` on, or cover that
    /// single month alone.
    var repeatsMonthly: Bool

    /// A `#RRGGBB` swatch from ``ColorPickerGrid``.
    var colorHex: String

    /// Whether an overall cap is set — separate from its amount, because "no cap" and
    /// "a cap of zero" are different budgets: with this off, `BudgetReport.totalLimit`
    /// falls back to the sum of the category limits.
    var hasTotalLimit: Bool

    private(set) var limitCategoryIDs: [UUID]

    private(set) var categories: [CategorySnapshot] = []

    /// Text for an ``ErrorBanner``: a failed load or a failed save.
    private(set) var errorMessage: String?

    /// While a save is in flight, so a second tap cannot save twice.
    private(set) var isSaving = false

    /// Becomes `.edit` once a new budget is created, so a retry after a
    /// failed limit save updates that budget instead of creating a second one.
    private(set) var intent: Intent

    /// What the amount fields are denominated in — a limit is only comparable to
    /// spend in the same currency.
    let currencyCode: String

    private var totalLimitField: MoneyFieldText
    private var limitFields: [UUID: MoneyFieldText]

    /// The limits this editor opened with, kept for their denormalized labels: a limit
    /// on a since-archived category still renders with its own name rather than
    /// vanishing the moment the picker stops offering it.
    private let seededLimits: [BudgetLimitSnapshot]

    private let budgetService: BudgetService
    private let categoryRepository: any CategoryRepository
    private let validator = BudgetDraftValidator()

    /// `month` is where a *new* budget starts — normally the month the list was
    /// showing, so creating one while looking at March does not start it in whatever
    /// month today falls in. `budgetService` is the only write path; `categories` is
    /// the read path for the picker. Neither is ever a `ModelContext`.
    init(
        existing: BudgetSnapshot? = nil,
        month: MonthKey,
        budgetService: BudgetService,
        categories categoryRepository: any CategoryRepository,
        currencyCode: String = "USD"
    ) {
        self.budgetService = budgetService
        self.categoryRepository = categoryRepository
        self.currencyCode = currencyCode

        if let existing {
            self.intent = .edit(existing.id)
            self.name = existing.name
            self.startMonth = existing.startMonth
            self.endMonth = existing.endMonth
            self.repeatsMonthly = existing.repeatsMonthly
            self.colorHex = existing.colorHex
            self.hasTotalLimit = existing.totalLimit != nil
            self.totalLimitField = MoneyFieldText(money: existing.totalLimit ?? .zero)

            let limits = existing.limits.filter { $0.categoryID != nil }
            self.limitCategoryIDs = limits.compactMap(\.categoryID)
            self.limitFields = Dictionary(
                uniqueKeysWithValues: limits.compactMap { limit in
                    limit.categoryID.map { ($0, MoneyFieldText(money: limit.limit)) }
                }
            )
            self.seededLimits = limits
        } else {
            self.intent = .create
            self.name = ""
            self.startMonth = month
            self.endMonth = nil
            self.repeatsMonthly = true
            self.colorHex = ColorPickerGrid.defaultSwatchHex
            self.hasTotalLimit = false
            self.totalLimitField = MoneyFieldText()
            self.limitCategoryIDs = []
            self.limitFields = [:]
            self.seededLimits = []
        }
    }

    // MARK: - Derived state

    var title: String { intent == .create ? "New budget" : "Edit budget" }

    /// The limit rows, each labelled by ``BudgetLimitEditorRow/resolve(categoryID:categories:seededLimits:)``.
    var limitRows: [BudgetLimitEditorRow] {
        limitCategoryIDs.map {
            BudgetLimitEditorRow.resolve(
                categoryID: $0,
                categories: categories,
                seededLimits: seededLimits
            )
        }
    }

    /// Categories that may still be given a limit: everything the picker offers
    /// that does not already have one.
    var availableCategories: [CategorySnapshot] {
        let taken = Set(limitCategoryIDs)
        return categories.filter { !taken.contains($0.id) }
    }

    /// What will be persisted. `sortIndex` follows the row order, which is also the
    /// order the limits are written in, so a new budget's lines read back in the
    /// order they were typed.
    var draft: BudgetDraft {
        BudgetDraft(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            startMonth: startMonth,
            endMonth: repeatsMonthly ? endMonth : nil,
            repeatsMonthly: repeatsMonthly,
            totalLimit: hasTotalLimit ? totalLimitField.money : nil,
            colorHex: colorHex,
            limits: limitCategoryIDs.enumerated().map { index, id in
                BudgetLimitDraft(categoryID: id, limit: limit(for: id), sortIndex: index)
            }
        )
    }

    var validationErrors: [ValidationError] { validator.validate(draft) }

    var canSave: Bool { validationErrors.isEmpty }

    /// `true` while the user has not entered anything of their own, so a new form
    /// does not accuse them of leaving fields blank before they have started.
    var isPristine: Bool {
        intent == .create && name.isEmpty && limitCategoryIDs.isEmpty
    }

    var nameErrorMessage: String? { message(for: [.emptyName, .nameTooLong]) }
    var monthErrorMessage: String? { message(for: [.budgetEndBeforeStart]) }
    var totalLimitErrorMessage: String? { message(for: [.negativeAmount]) }
    var colorErrorMessage: String? { message(for: [.invalidColorHex]) }

    var limitsErrorMessage: String? {
        message(for: [.noBudgetLimits, .duplicateBudgetLimitCategory, .negativeLimit])
    }

    // MARK: - Amounts

    /// The overall cap as editable decimal text; ``MoneyFieldText`` does the
    /// sanitising, so no view hands this type an unparsed string.
    var totalLimitText: String {
        get { totalLimitField.text }
        set { totalLimitField.text = newValue }
    }

    func amountText(for categoryID: UUID) -> String { limitFields[categoryID]?.text ?? "" }

    func setAmountText(_ text: String, for categoryID: UUID) {
        var field = limitFields[categoryID] ?? MoneyFieldText()
        field.text = text
        limitFields[categoryID] = field
    }

    /// One category's limit as money. Zero is legitimate — a "no spend allowed"
    /// envelope — which is why the validator only rejects a negative one.
    func limit(for categoryID: UUID) -> Money { limitFields[categoryID]?.money ?? .zero }

    // MARK: - Limit list

    func addLimit(categoryID: UUID) {
        guard !limitCategoryIDs.contains(categoryID) else { return }
        limitCategoryIDs.append(categoryID)
        limitFields[categoryID] = MoneyFieldText()
    }

    func removeLimit(categoryID: UUID) {
        limitCategoryIDs.removeAll { $0 == categoryID }
        limitFields[categoryID] = nil
    }

    // MARK: - Reference data

    /// Loads the categories the picker offers.
    ///
    /// Narrowed with `CategoryKind.allows(_:)` rather than by an exact-kind query,
    /// which would miss every `.both` category — the trap `CategoryRepository`
    /// documents. Income categories are excluded because `BudgetProgressCalculator`
    /// counts expenses only, so such a limit could never be satisfied or exceeded.
    func loadReferenceData() {
        do {
            categories = try categoryRepository.unarchived().filter { $0.kind.allows(.expense) }
        } catch {
            categories = []
            errorMessage = "Couldn't load your categories. Please try again."
        }
    }

    // MARK: - Saving

    /// Persists the budget and its limits, returning `true` when everything landed.
    ///
    /// Budget first, then each limit, then the removals. A failure part-way through
    /// leaves the budget saved with the limits that did land, the sheet open and the
    /// reason on ``errorMessage`` — the honest outcome, since the service commits per
    /// call and claiming otherwise would describe a state the store is not in.
    func save() async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }

        let errors = validationErrors
        guard errors.isEmpty else {
            errorMessage = ServiceError.validationFailed(errors).message
            return false
        }

        do {
            switch intent {
            case .create:
                let id = try await budgetService.create(draft)
                intent = .edit(id)
                try await applyLimits(to: id)
            case .edit(let id):
                try await budgetService.update(id, with: draft)
                try await applyLimits(to: id)
            }
            errorMessage = nil
            return true
        } catch {
            if let serviceError = error as? ServiceError {
                errorMessage = serviceError.message
            } else {
                errorMessage = "Couldn't save this budget. Please try again."
            }
            return false
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Private

    /// The categories that had limits when the editor opened. Saving removes the ones
    /// the user took off; without this the removal would be invisible, because the
    /// service only ever writes the limits it is handed.
    private var originalLimitCategoryIDs: Set<UUID> {
        Set(seededLimits.compactMap(\.categoryID))
    }

    private func applyLimits(to budgetID: UUID) async throws {
        for categoryID in limitCategoryIDs {
            try await budgetService.setLimit(
                budgetID: budgetID,
                categoryID: categoryID,
                limit: limit(for: categoryID)
            )
        }
        for removed in originalLimitCategoryIDs.subtracting(limitCategoryIDs) {
            try await budgetService.removeLimit(budgetID: budgetID, categoryID: removed)
        }
    }

    private func message(for candidates: [ValidationError]) -> String? {
        guard !isPristine else { return nil }
        return validationErrors.first { candidates.contains($0) }?.message
    }
}
