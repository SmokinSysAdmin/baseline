import Foundation
import Observation
import SwiftData

/// Every write to a recurring rule goes through here.
///
/// ## Why this type exists in the feature layer
/// `Baseline/Data/Services` ships `RecurringPostingService`, which turns due
/// occurrences into transactions, and nothing that creates, edits, pauses or deletes a
/// *rule* — `RecurringRuleMapper.apply` even documents that the relationships are
/// "resolved from the draft's IDs by the service", a service that does not exist yet. So
/// this is that service, shaped exactly like the ones in the data layer — a `@MainActor
/// struct` over a `ModelContext`, validating with the domain validator, saving through
/// `saveOrThrow`, throwing `ServiceError` — and living here only until it can move next
/// to its siblings. **Nothing about it belongs to a view**: views call view-model
/// methods, the view model owns this, and no `ModelContext` ever reaches a `body`.
///
/// It follows the data layer's two ordering rules. Insert before assigning
/// relationships, because a relationship established between objects that are not yet in
/// the same context can trap. And never touch `occurrenceIndex`, which is posting
/// *progress* rather than configuration: resetting it on an edit would make the next
/// pass re-examine every occurrence since the anchor.
@MainActor
struct RecurringRuleWriter {

    private let context: ModelContext
    private let validator = RecurringRuleDraftValidator()
    private let scheduler = RecurrenceScheduler()

    init(context: ModelContext) {
        self.context = context
    }

    /// Validates `draft`, persists it as a new rule, and returns its id.
    @discardableResult
    func create(
        _ draft: RecurringRuleDraft,
        accountID: UUID?,
        categoryID: UUID?,
        calendar: Calendar,
        now: Date = Date()
    ) throws -> UUID {
        try validate(draft)

        let record = RecurringRuleRecord()
        context.insert(record)
        RecurringRuleMapper.apply(draft, to: record)
        record.createdAt = now
        record.account = try account(accountID)
        record.category = try category(categoryID)
        refreshNextDueDate(of: record, calendar: calendar, fallback: draft.anchorDate)

        try context.saveOrThrow(operation: "create recurring rule")
        return record.id
    }

    /// Validates `draft` and applies it to the existing rule `id`.
    ///
    /// The posting cursor is deliberately left where it is. Moving the anchor date back
    /// therefore does **not** make the rule re-post history: occurrences before the
    /// cursor are considered already posted, which is the behaviour that keeps an edit
    /// from silently inventing transactions.
    func update(
        _ id: UUID,
        with draft: RecurringRuleDraft,
        accountID: UUID?,
        categoryID: UUID?,
        calendar: Calendar
    ) throws {
        try validate(draft)

        let record = try rule(id)
        RecurringRuleMapper.apply(draft, to: record)
        record.account = try account(accountID)
        record.category = try category(categoryID)
        refreshNextDueDate(of: record, calendar: calendar, fallback: draft.anchorDate)

        try context.saveOrThrow(operation: "update recurring rule")
    }

    /// Pauses or resumes a rule. A paused rule produces no due occurrences at all, so
    /// this is the reversible way to stop one without losing it.
    func setActive(_ id: UUID, isActive: Bool, calendar: Calendar) throws {
        let record = try rule(id)
        record.isActive = isActive
        refreshNextDueDate(of: record, calendar: calendar, fallback: record.anchorDate)
        try context.saveOrThrow(operation: "set recurring rule active")
    }

    /// Deletes a rule. Transactions it already posted survive it — they reference their
    /// origin rule through a plain `UUID?` with no relationship to cascade.
    func delete(_ id: UUID) throws {
        let record = try rule(id)
        context.delete(record)
        try context.saveOrThrow(operation: "delete recurring rule")
    }

    // MARK: - Private

    private func validate(_ draft: RecurringRuleDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else { throw ServiceError.validationFailed(errors) }
    }

    /// Recomputes the denormalized `nextDueDate` cache from the rule's current state,
    /// falling back to the anchor when the scheduler has nothing to offer (a paused rule,
    /// or one past its end date). The cache is only ever used to narrow a fetch, so a
    /// fallback can cost a wasted fetch and can never post a wrong transaction.
    private func refreshNextDueDate(of record: RecurringRuleRecord, calendar: Calendar, fallback: Date) {
        let snapshot = RecurringRuleMapper.snapshot(from: record)
        record.nextDueDate = scheduler.nextDueDate(rule: snapshot, calendar: calendar) ?? fallback
    }

    private func rule(_ id: UUID) throws -> RecurringRuleRecord {
        try first(RecordPredicates.recurringRule(id: id), entity: "Recurring rule", id: id)
    }

    private func account(_ id: UUID?) throws -> AccountRecord? {
        guard let id else { return nil }
        return try first(RecordPredicates.account(id: id), entity: "Account", id: id)
    }

    private func category(_ id: UUID?) throws -> CategoryRecord? {
        guard let id else { return nil }
        return try first(RecordPredicates.category(id: id), entity: "Category", id: id)
    }

    /// One fetch-by-identity, shared by the three lookups above so each of them is a
    /// single line and none of them writes its own `#Predicate` — every predicate in the
    /// app lives in `RecordPredicates`, which is the one file allowed to contain them.
    private func first<T: PersistentModel>(
        _ predicate: Predicate<T>,
        entity: String,
        id: UUID
    ) throws -> T {
        var descriptor = FetchDescriptor<T>(predicate: predicate)
        descriptor.fetchLimit = 1
        let records: [T]
        do {
            records = try context.fetch(descriptor)
        } catch {
            throw ServiceError.fetchFailed(operation: "\(entity) by id", underlying: error)
        }
        guard let record = records.first else {
            throw ServiceError.notFound(entity: entity, id: id)
        }
        return record
    }
}

/// The state behind the recurring editor: one ``RecurringRuleDraft`` assembled from the
/// fields on screen, plus the account and category the draft itself cannot carry.
///
/// ## Why the ids are separate from the draft
/// `RecurringRuleDraft` has no `accountID`/`categoryID` — by design, documented on the
/// draft itself — so they are held here and passed to ``RecurringRuleWriter`` alongside
/// it. Both may stay `nil`: `RecurringPostingService` posts an occurrence with no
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

    let intent: Intent

    private var storedKind: TransactionKind
    private var amountField: MoneyFieldText
    private let writer: RecurringRuleWriter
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
        writer: RecurringRuleWriter,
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
    func save() -> Bool {
        let errors = validationErrors
        guard errors.isEmpty else {
            errorMessage = ServiceError.validationFailed(errors).message
            return false
        }

        do {
            switch intent {
            case .create:
                try writer.create(
                    draft,
                    accountID: selectedAccountID,
                    categoryID: selectedCategoryID,
                    calendar: calendar
                )
            case .edit(let id):
                try writer.update(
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
