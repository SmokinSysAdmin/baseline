import Foundation
import Observation

/// The state behind the recurring editor: one ``RecurringRuleDraft`` assembled from the
/// fields on screen, plus the account and category the draft itself cannot carry.
///
/// ## Why the ids are separate from the draft
/// `RecurringRuleDraft` has no `accountID`/`categoryID` — by design, documented on the
/// draft itself — so they are held here and passed to ``RecurringService`` alongside
/// it. Both may stay `nil`: `RecurringService` posts an occurrence with no
/// account rather than dropping it, because the money is real either way, and the form
/// says as much instead of refusing to save.
///
/// ## Auto-post is off unless the user says otherwise
/// ``autoPost`` starts `false` for a new rule, matching the record default. A budgeting
/// app that invents entries nobody typed destroys trust in every total it shows, so the
/// toggle's own copy explains what it does before it is switched on.
@Observable
@MainActor
final class RecurringEditorViewModel {

    enum Intent: Equatable {
        case create
        case edit(UUID)
    }

    // MARK: - Editable fields

    var name: String
    var cadence: RecurrenceCadence
    var anchorDate: Date
    var endDate: Date?
    var autoPost: Bool
    var note: String

    private(set) var selectedAccountID: UUID?
    private(set) var selectedCategoryID: UUID?
    private(set) var accounts: [AccountSnapshot] = []
    private(set) var categories: [CategorySnapshot] = []
    private(set) var errorMessage: String?

    /// While a save is in flight, so a second tap cannot save twice.
    private(set) var isSaving = false

    let intent: Intent

    private var storedKind: TransactionKind
    private var amountField: MoneyFieldText
    private let writer: RecurringService
    private let accountRepository: any AccountRepository
    private let categoryRepository: any CategoryRepository
    private let calendar: Calendar
    private let validator = RecurringRuleDraftValidator()

    /// - Parameters:
    ///   - existing: The rule to edit, or `nil` to create one.
    ///   - anchorDate: What a new rule's first occurrence defaults to — passed in rather
    ///     than read from the clock here, so a preview or test pins it.
    ///   - writer: The only write path. Views never see it.
    init(
        existing: RecurringRuleSnapshot? = nil,
        anchorDate: Date,
        writer: RecurringService,
        accounts accountRepository: any AccountRepository,
        categories categoryRepository: any CategoryRepository,
        calendar: Calendar
    ) {
        self.writer = writer
        self.accountRepository = accountRepository
        self.categoryRepository = categoryRepository
        self.calendar = calendar

        if let existing {
            self.intent = .edit(existing.id)
            self.name = existing.name
            self.storedKind = existing.kind
            self.cadence = existing.cadence
            self.anchorDate = existing.anchorDate
            self.endDate = existing.endDate
            self.autoPost = existing.autoPost
            self.note = existing.note
            self.amountField = MoneyFieldText(money: existing.amount)
            self.selectedAccountID = existing.accountID
            self.selectedCategoryID = existing.categoryID
        } else {
            self.intent = .create
            self.name = ""
            self.storedKind = .expense
            self.cadence = .monthly
            self.anchorDate = anchorDate
            self.endDate = nil
            self.autoPost = false
            self.note = ""
            self.amountField = MoneyFieldText()
            self.selectedAccountID = nil
            self.selectedCategoryID = nil
        }
    }

    // MARK: - Derived state

    var title: String { intent == .create ? "New recurring item" : "Edit recurring item" }

    /// Money in or money out.
    ///
    /// A computed property with a setter rather than a stored one, because flipping the
    /// direction has a consequence: a category that cannot tag the new direction is
    /// cleared instead of being left to fail validation on a field the user is no longer
    /// looking at.
    var kind: TransactionKind {
        get { storedKind }
        set {
            storedKind = newValue
            if let id = selectedCategoryID,
               let category = categories.first(where: { $0.id == id }),
               !category.kind.allows(newValue) {
                selectedCategoryID = nil
            }
        }
    }

    /// The amount, as editable decimal text; ``MoneyFieldText`` does the sanitising.
    var amountText: String {
        get { amountField.text }
        set { amountField.text = newValue }
    }

    var amount: Money { amountField.money }

    /// What the amount is denominated in: the chosen account's currency, because that is
    /// what a posted occurrence will be recorded in.
    var currencyCode: String {
        selectedAccount?.currencyCode ?? accounts.first?.currencyCode ?? "USD"
    }

    var selectedAccount: AccountSnapshot? {
        accounts.first { $0.id == selectedAccountID }
    }

    var selectedCategory: CategorySnapshot? {
        categories.first { $0.id == selectedCategoryID }
    }

    /// Accounts a rule may draw on: unarchived only, since archiving is precisely the
    /// statement that an account should take no new entries.
    var selectableAccounts: [AccountSnapshot] {
        accounts.filter { !$0.isArchived }
    }

    /// Categories that may tag this direction, via `CategoryKind.allows(_:)` — the
    /// domain rule, applied in Swift, rather than an exact-kind query that would drop
    /// every `.both` category.
    var selectableCategories: [CategorySnapshot] {
        categories.filter { !$0.isArchived && $0.kind.allows(storedKind) }
    }

    var draft: RecurringRuleDraft {
        RecurringRuleDraft(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: amount,
            kind: storedKind,
            cadence: cadence,
            anchorDate: anchorDate,
            endDate: endDate,
            autoPost: autoPost,
            note: note
        )
    }

    var validationErrors: [ValidationError] { validator.validate(draft) }

    var canSave: Bool { validationErrors.isEmpty }

    var isPristine: Bool { intent == .create && name.isEmpty && amount.isZero }

    var nameErrorMessage: String? { message(for: [.emptyName, .nameTooLong]) }
    var amountErrorMessage: String? { message(for: [.nonPositiveAmount, .amountTooLarge]) }
    var endDateErrorMessage: String? { message(for: [.recurringEndBeforeAnchor]) }

    /// A plain-language description of what this rule will do, shown under the form so
    /// the schedule is readable before it is saved rather than only afterwards.
    var scheduleSummary: String {
        let cadenceText = cadence.displayName.lowercased()
        let firstDate = anchorDate.formatted(.dateTime.day().month(.abbreviated).year())
        let ending = endDate.map { ", until \($0.formatted(.dateTime.day().month(.abbreviated).year()))" } ?? ""
        let posting = autoPost ? "posts by itself" : "waits for you to post it"
        return "Repeats \(cadenceText) from \(firstDate)\(ending), and \(posting)."
    }

    // MARK: - Selection

    func select(accountID: UUID) { selectedAccountID = accountID }

    func select(categoryID: UUID) { selectedCategoryID = categoryID }

    func clearCategory() { selectedCategoryID = nil }

    // MARK: - Reference data

    func loadReferenceData() {
        do {
            accounts = try accountRepository.all()
            categories = try categoryRepository.all()
            // A new rule with exactly one usable account does not need the user to pick
            // it; a rule with several must not have one guessed for it.
            if selectedAccountID == nil, selectableAccounts.count == 1 {
                selectedAccountID = selectableAccounts.first?.id
            }
        } catch {
            errorMessage = "Couldn't load your accounts and categories. Please try again."
        }
    }

    // MARK: - Saving

    /// Persists the rule, returning `true` when it landed.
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
                try await writer.create(
                    draft,
                    accountID: selectedAccountID,
                    categoryID: selectedCategoryID,
                    calendar: calendar
                )
            case .edit(let id):
                try await writer.update(
                    id,
                    with: draft,
                    accountID: selectedAccountID,
                    categoryID: selectedCategoryID,
                    calendar: calendar
                )
            }
            errorMessage = nil
            return true
        } catch {
            if let serviceError = error as? ServiceError {
                errorMessage = serviceError.message
            } else {
                errorMessage = "Couldn't save this recurring item. Please try again."
            }
            return false
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Private

    private func message(for candidates: [ValidationError]) -> String? {
        guard !isPristine else { return nil }
        return validationErrors.first { candidates.contains($0) }?.message
    }
}
