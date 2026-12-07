import Foundation
import Observation

/// The state behind the transaction editor: one ``TransactionDraft``, one
/// ``MoneyInputBuffer``, and the rules that keep the two — plus the chosen
/// category — consistent with each other.
///
/// ## Digits flow one way
/// keypad → ``MoneyInputBuffer`` → `draft.amount`. The buffer is the only thing that
/// knows how typed digits become an amount (see its doc comment: no decimal separator
/// is ever parsed), and `draft.amount` is refreshed from it after every keystroke.
/// Nothing writes `draft.amount` directly, which is why `draft` is `private(set)` and
/// the editable fields are exposed one at a time below.
///
/// ## The category/kind invariant, and why it is enforced here
/// A category declares which directions it may tag (`CategoryKind.allows(_:)`), so
/// ``selectableCategories`` offers only categories that allow the draft's current
/// kind, **and** changing the kind re-checks the category already chosen. Without
/// the second rule a user could pick "Groceries", flip to Income, and build a draft
/// the validator rejects with `categoryKindMismatch` while the screen still shows a
/// perfectly reasonable-looking category — the error would be true and its cause
/// invisible. Clearing the field makes the consequence of the flip visible at the
/// moment it happens.
///
/// ## Why inline errors are hidden on an untouched draft
/// A brand-new draft is invalid by definition, and three complaints on a form nobody
/// has typed into yet reads as a broken screen. They appear once anything is touched
/// (see ``isPristine``), where they read as a list of what is left to do.
/// ``canSave`` is honest the whole time, so the Save control never lies.
@Observable
@MainActor
final class TransactionEditorViewModel {

    /// Whether this editor is creating an entry or changing an existing one. Carries
    /// the id rather than the whole snapshot: the draft already holds every editable
    /// value, and a second copy would only invite drift.
    enum Intent: Equatable {
        case create
        case edit(UUID)
    }

    /// What will be persisted. Read-only from outside; every mutation goes through a
    /// named method or one of the field properties below.
    private(set) var draft: TransactionDraft

    /// The keypad's accumulator, exposed so a caller can tell an untouched amount
    /// from a deliberate zero.
    private(set) var buffer: MoneyInputBuffer

    private(set) var availableAccounts: [AccountSnapshot] = []
    private(set) var availableCategories: [CategorySnapshot] = []

    /// Text for an ``ErrorBanner``: a failed load, or a failed save.
    private(set) var errorMessage: String?

    /// While a save is in flight, so a second tap cannot save twice.
    private(set) var isSaving = false

    let intent: Intent

    private let transactionService: TransactionService
    private let accountRepository: any AccountRepository
    private let categoryRepository: any CategoryRepository
    private let validator = TransactionDraftValidator()

    /// The instant this editor was opened, captured once rather than read per
    /// validation pass: the date window must not shift under someone mid-entry, and a
    /// test can pin every boundary. It is also the stamp handed to the service, so
    /// timestamps and the validated window agree.
    private let now: Date

    private let calendar: Calendar

    /// `existing` is the entry being edited, or `nil` to create one. The service is
    /// the only write path, and the two repositories are
    /// the pickers' read paths. `calendar` defaults to the canonical UTC calendar so
    /// this type is constructible without an `AppEnvironment`; the app passes the
    /// user's own.
    init(
        existing: TransactionSnapshot? = nil,
        transactionService: TransactionService,
        accounts: any AccountRepository,
        categories: any CategoryRepository,
        now: Date = Date(),
        calendar: Calendar = .baselineUTC
    ) {
        self.transactionService = transactionService
        self.accountRepository = accounts
        self.categoryRepository = categories
        self.now = now
        self.calendar = calendar

        if let existing {
            self.intent = .edit(existing.id)
            self.draft = TransactionDraft(
                amount: existing.amount,
                kind: existing.kind,
                date: existing.date,
                note: existing.note,
                payee: existing.payee,
                accountID: existing.accountID,
                categoryID: existing.categoryID
            )
            self.buffer = Self.makeBuffer(for: existing.amount)
        } else {
            self.intent = .create
            self.draft = TransactionDraft(amount: .zero, kind: .expense, date: now)
            self.buffer = MoneyInputBuffer()
        }
    }

    // MARK: - Editable fields

    /// The direction of the entry. Setting it re-checks the chosen category — see
    /// the type's doc comment for why that matters.
    var kind: TransactionKind {
        get { draft.kind }
        set { setKind(newValue) }
    }

    var date: Date { get { draft.date } set { draft.date = newValue } }

    var payee: String { get { draft.payee } set { draft.payee = newValue } }

    var note: String { get { draft.note } set { draft.note = newValue } }

    // MARK: - Per-field messages

    var amountErrorMessage: String? { message(for: [.nonPositiveAmount, .amountTooLarge]) }
    var accountErrorMessage: String? { message(for: [.missingAccount]) }
    var categoryErrorMessage: String? { message(for: [.missingCategory, .categoryKindMismatch]) }
    var dateErrorMessage: String? { message(for: [.dateTooFarInPast, .dateTooFarInFuture]) }

    // MARK: - Derived state

    /// Categories that may tag an entry of the draft's current kind.
    /// `CategoryKind.allows(_:)` rather than an equality check, so a `.both` category
    /// (a transfer, a refund) is offered for either direction — the exact mistake
    /// `CategoryRepository`'s doc comment warns about.
    var selectableCategories: [CategorySnapshot] {
        availableCategories.filter { !$0.isArchived && $0.kind.allows(draft.kind) }
    }

    var selectableAccounts: [AccountSnapshot] { availableAccounts.filter { !$0.isArchived } }

    /// The chosen account, once the list has loaded. `nil` also covers one that has
    /// since been archived or deleted.
    var selectedAccount: AccountSnapshot? {
        guard let accountID = draft.accountID else { return nil }
        return availableAccounts.first { $0.id == accountID }
    }

    var selectedCategory: CategorySnapshot? {
        guard let categoryID = draft.categoryID else { return nil }
        return availableCategories.first { $0.id == categoryID }
    }

    /// The currency the amount is displayed in: the chosen account's, then the
    /// first account's, then `"USD"`. Display only — a transaction is always
    /// denominated in its account's currency, which `TransactionService` copies
    /// across on save, so there is no currency control on this form.
    var currencyCode: String {
        selectedAccount?.currencyCode ?? availableAccounts.first?.currencyCode ?? "USD"
    }

    /// Every rule the draft currently fails, through the **complete** validation
    /// overload: the context-free one `TransactionService` runs on save cannot see the
    /// category, so it would pass a kind mismatch straight through.
    var validationErrors: [ValidationError] {
        validator.validate(draft, category: selectedCategory, now: now, calendar: calendar)
    }

    var canSave: Bool { validationErrors.isEmpty }

    /// `true` while the user has not entered or chosen anything.
    var isPristine: Bool {
        buffer.digits.isEmpty
            && draft.accountID == nil
            && draft.categoryID == nil
            && draft.payee.isEmpty
            && draft.note.isEmpty
    }

    var isEditingExistingEntry: Bool { intent != .create }

    /// Screen title. Short, because it sits above a large amount.
    var title: String { isEditingExistingEntry ? "Edit entry" : "New entry" }

    // MARK: - Amount entry

    func appendDigit(_ digit: Int) {
        buffer.append(digit: digit)
        syncAmount()
    }

    func deleteDigit() {
        buffer.deleteLast()
        syncAmount()
    }

    func clearAmount() {
        buffer.clear()
        syncAmount()
    }

    // MARK: - Selection

    func select(accountID: UUID?) { draft.accountID = accountID }

    func select(categoryID: UUID?) { draft.categoryID = categoryID }

    /// Changes the direction of the entry, clearing the category when the new direction
    /// is one it does not allow. A category id this type has never seen — the list
    /// failed to load, or the entry being edited uses an archived one — is left alone:
    /// clearing on a guess would throw away a legitimate choice.
    func setKind(_ newKind: TransactionKind) {
        guard draft.kind != newKind else { return }
        draft.kind = newKind
        reconcileCategoryWithKind()
    }

    // MARK: - Loading and saving

    /// Loads the accounts and categories the pickers offer. Nothing is pre-selected on
    /// purpose: an account silently chosen on the user's behalf is an entry filed
    /// against the wrong card, and the missing choice is already reported as a field
    /// error the moment they start typing.
    func loadReferenceData() {
        do {
            availableAccounts = try accountRepository.unarchived()
            availableCategories = try categoryRepository.unarchived()
            reconcileCategoryWithKind()
        } catch {
            report(error, fallback: "Couldn't load your accounts and categories.")
        }
    }

    /// Persists the draft, returning `true` when it landed. A `Bool` rather than a
    /// `throws` because there is exactly one thing the caller does with the answer —
    /// dismiss, or stay open — and the reason for a failure is already on
    /// ``errorMessage`` in words written for a person.
    func save() async -> Bool {
        guard !isSaving else { return false }
        let errors = validationErrors
        guard errors.isEmpty else {
            errorMessage = ServiceError.validationFailed(errors).message
            return false
        }

        isSaving = true
        defer { isSaving = false }
        do {
            switch intent {
            case .create:
                try await transactionService.create(draft, now: now)
            case .edit(let id):
                try await transactionService.update(id, with: draft, now: now)
            }
            errorMessage = nil
            return true
        } catch {
            report(error, fallback: "Couldn't save this entry. Please try again.")
            return false
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Private

    /// Mirrors the buffer onto the draft after every keystroke, so the two can
    /// never disagree — cheaper to guarantee than to debug.
    private func syncAmount() { draft.amount = buffer.money }

    private func reconcileCategoryWithKind() {
        guard let category = selectedCategory, !category.kind.allows(draft.kind) else { return }
        draft.categoryID = nil
    }

    /// The first of `candidates` the draft currently fails, or `nil` — and always
    /// `nil` while the draft is untouched.
    private func message(for candidates: [ValidationError]) -> String? {
        guard !isPristine else { return nil }
        return validationErrors.first { candidates.contains($0) }?.message
    }

    private func report(_ error: Error, fallback: String) {
        if let serviceError = error as? ServiceError {
            errorMessage = serviceError.message
        } else {
            errorMessage = fallback
        }
    }

    /// Seeds a buffer so backspacing an existing amount behaves exactly as it
    /// would for one just typed. `MoneyInputBuffer` takes only digits, so the
    /// minor-unit count is re-typed into it here; the `if let` keeps a
    /// force-unwrap out of a loop over characters that are always digits.
    private static func makeBuffer(for money: Money) -> MoneyInputBuffer {
        var buffer = MoneyInputBuffer()
        for character in String(money.magnitude.minorUnits) {
            if let digit = character.wholeNumberValue {
                buffer.append(digit: digit)
            }
        }
        return buffer
    }
}
