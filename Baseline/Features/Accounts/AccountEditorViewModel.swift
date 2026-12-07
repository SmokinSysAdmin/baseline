import Foundation
import Observation

/// The state behind the account editor: one ``AccountDraft`` assembled from the
/// fields on screen, plus the keypad accumulator that feeds the opening balance.
///
/// ## The opening balance may be negative, and the sign is its own control
/// A credit card does not start at zero — its opening balance is the statement
/// balance at the moment the user starts tracking it, which is a debt.
/// `AccountDraftValidator` accepts that: it rejects an absurd *magnitude* in
/// either direction and never rejects a minus sign (see
/// `AccountDraft.openingBalance`).
///
/// `MoneyInputBuffer` only accepts digits — deliberately, so no locale's decimal
/// separator is ever parsed — so there is no minus key to press. The sign is
/// therefore a separate, explicit control (``isOpeningBalanceNegative``) rather
/// than a character in the input, which also means the user can see the direction
/// of the balance stated in words instead of inferring it from one thin glyph.
///
/// ## Why the currency code is not uppercased for the user
/// `ValidationRules.isValidCurrencyCode` requires three uppercase ASCII letters
/// and rejects anything else rather than normalising it, and this type does not
/// quietly repair the value either. Silently turning `"usd"` into `"USD"` is the
/// same class of help that turns `"US"` into `"USD"`: it makes a typo look like
/// an intention. The field asks for capitals, the error says what is wrong, and
/// the user fixes it once.
///
/// ## Why inline errors are hidden until something is touched
/// A brand-new draft is invalid by definition, and a form that complains before
/// anybody has typed reads as broken. ``isPristine`` suppresses the per-field
/// messages until then; ``canSave`` is honest the whole time, so the Save control
/// never lies.
@Observable
@MainActor
final class AccountEditorViewModel {

    /// Whether this editor is creating an account or changing one.
    enum Intent: Equatable {
        case create
        case edit(UUID)
    }

    // MARK: - Editable fields

    /// Bound straight to a `TextField`. Trimmed when the draft is assembled, not
    /// as the user types — trimming mid-typing eats the space before a second
    /// word.
    var name: String

    /// Cash or card. Does not touch the sign of the opening balance: a card
    /// *usually* starts negative, but guessing on the user's behalf would
    /// silently rewrite a figure they had already entered.
    var kind: AccountKind

    /// ISO 4217 code, as typed.
    var currencyCode: String

    /// An allowlisted `IconCatalog` account symbol.
    var symbolName: String

    /// A `#RRGGBB` string from ``ColorPickerGrid``.
    var colorHex: String

    /// Whether the opening balance is money owed rather than money held.
    var isOpeningBalanceNegative: Bool

    /// The digits typed so far. Read-only from outside: every change goes
    /// through ``appendDigit(_:)`` or ``deleteDigit()``.
    private(set) var buffer: MoneyInputBuffer

    /// Text for an ``ErrorBanner``: a failed save.
    private(set) var errorMessage: String?

    /// While a save is in flight, so a second tap cannot save twice.
    private(set) var isSaving = false

    let intent: Intent

    private let accountService: AccountService
    private let validator = AccountDraftValidator()

    /// The existing account's manual ordering, carried through unchanged.
    ///
    /// Ordering is not edited on this form — it belongs to a drag-reorder
    /// gesture in the list — but the draft has to carry *something*, and
    /// carrying the old value means saving a name change cannot silently
    /// re-sort the user's accounts.
    private let sortIndex: Int

    /// - Parameters:
    ///   - existing: The account to edit, or `nil` to create one.
    ///   - accountService: The only write path.
    ///   - defaultCurrencyCode: What a new account starts in. Passed in — from
    ///     the accounts already on file — rather than hardcoded here, so the
    ///     second account a non-dollar user creates does not default to USD.
    init(
        existing: AccountSnapshot? = nil,
        accountService: AccountService,
        defaultCurrencyCode: String = "USD"
    ) {
        self.accountService = accountService

        if let existing {
            self.intent = .edit(existing.id)
            self.name = existing.name
            self.kind = existing.kind
            self.currencyCode = existing.currencyCode
            self.symbolName = existing.symbolName
            self.colorHex = existing.colorHex
            self.isOpeningBalanceNegative = existing.openingBalance.isNegative
            self.buffer = Self.makeBuffer(for: existing.openingBalance)
            self.sortIndex = existing.sortIndex
        } else {
            self.intent = .create
            self.name = ""
            self.kind = .cash
            self.currencyCode = defaultCurrencyCode
            self.symbolName = Self.defaultSymbolName
            self.colorHex = Self.defaultColorHex
            self.isOpeningBalanceNegative = false
            self.buffer = MoneyInputBuffer()
            self.sortIndex = 0
        }
    }

    // MARK: - Derived state

    /// The signed opening balance: the typed magnitude, negated when the user
    /// has said this account starts in debt.
    var openingBalance: Money {
        isOpeningBalanceNegative ? buffer.money.negated : buffer.money
    }

    /// What will be persisted. The name is trimmed here, so the value that is
    /// stored is the same one the validator measured — the rule
    /// `ValidationRules.nameErrors(for:)` documents.
    var draft: AccountDraft {
        AccountDraft(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind,
            openingBalance: openingBalance,
            currencyCode: currencyCode,
            symbolName: symbolName,
            colorHex: colorHex,
            sortIndex: sortIndex
        )
    }

    var validationErrors: [ValidationError] { validator.validate(draft) }

    var canSave: Bool { validationErrors.isEmpty }

    var isEditingExistingAccount: Bool { intent != .create }

    var title: String { isEditingExistingAccount ? "Edit account" : "New account" }

    /// `true` while the user has not entered anything of their own.
    var isPristine: Bool {
        !isEditingExistingAccount
            && name.isEmpty
            && buffer.digits.isEmpty
            && !isOpeningBalanceNegative
    }

    // MARK: - Per-field messages

    var nameErrorMessage: String? { message(for: [.emptyName, .nameTooLong]) }
    var openingBalanceErrorMessage: String? { message(for: [.amountTooLarge]) }
    var currencyErrorMessage: String? { message(for: [.invalidCurrencyCode]) }
    var symbolErrorMessage: String? { message(for: [.emptySymbolName]) }
    var colorErrorMessage: String? { message(for: [.invalidColorHex]) }

    // MARK: - Amount entry

    func appendDigit(_ digit: Int) { buffer.append(digit: digit) }

    func deleteDigit() { buffer.deleteLast() }

    /// Flips the opening balance between held and owed.
    func toggleOpeningBalanceSign() { isOpeningBalanceNegative.toggle() }

    // MARK: - Saving

    /// Persists the draft, returning `true` when it landed.
    ///
    /// A `Bool` rather than `throws` because there is exactly one thing the
    /// caller does with the answer — dismiss, or stay open — and the reason for a
    /// failure is already on ``errorMessage`` in words written for a person.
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
                try await accountService.create(draft)
            case .edit(let id):
                try await accountService.update(id, with: draft)
            }
            errorMessage = nil
            return true
        } catch {
            if let serviceError = error as? ServiceError {
                errorMessage = serviceError.message
            } else {
                errorMessage = "Couldn't save this account. Please try again."
            }
            return false
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Private

    /// The first icon in `IconCatalog.accountGroups`, which is also the default
    /// on a fresh `AccountRecord`. Resolved through the catalog rather than
    /// written as a string here, so the default can never drift off the
    /// allowlist and render as a blank glyph.
    private static var defaultSymbolName: String {
        IconCatalog.allAccountIcons.first?.symbolName ?? IconCatalog.fallbackSymbolName
    }

    /// A swatch from the fixed palette, so a new account is already valid rather
    /// than starting with an empty colour the validator rejects. Read from
    /// ``ColorPickerGrid`` rather than written as a hex string here, which would
    /// be the one raw colour literal in the feature.
    private static var defaultColorHex: String {
        ColorPickerGrid.defaultSwatchHex
    }

    private func message(for candidates: [ValidationError]) -> String? {
        guard !isPristine else { return nil }
        return validationErrors.first { candidates.contains($0) }?.message
    }

    /// Seeds a buffer so backspacing an existing balance behaves exactly as it
    /// would for one just typed. The magnitude's minor units are re-typed into
    /// it, digit by digit; the `if let` keeps a force-unwrap out of a loop over
    /// characters that are always digits.
    private static func makeBuffer(for money: Money) -> MoneyInputBuffer {
        var buffer = MoneyInputBuffer()
        guard !money.isZero else { return buffer }
        for character in String(money.magnitude.minorUnits) {
            if let digit = character.wholeNumberValue {
                buffer.append(digit: digit)
            }
        }
        return buffer
    }
}
