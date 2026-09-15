import Foundation

/// Every problem a draft validator in this directory can report.
///
/// ## One flat enum, not one per draft type
/// `TransactionDraftValidator`, `AccountDraftValidator` and the rest all
/// return `[ValidationError]` rather than their own bespoke error types.
/// Draft fields overlap heavily -- almost everything has a name, an amount,
/// or a colour -- so a shared vocabulary means `ServiceError.validationFailed`
/// (see `Baseline/Data/Services/ServiceError.swift`) can carry the result of
/// *any* validator without a `switch` over which kind of draft failed, and a
/// future shared form component can render any of these without knowing
/// which entity it is editing.
///
/// ## `message` is deliberately generic and never mentions a type
/// `message` is plain, user-facing text with no field name, no entity name,
/// and no implementation detail (`nil`, `Optional`, an error code, a Swift
/// type name). A form that shows this text next to the specific control that
/// failed does not need the sentence to repeat which control that is; a form
/// that cannot resolve one is far better off with "Enter a name." than with
/// "TransactionDraft.payee failed validation: Optional("")". See
/// `ValidationTests` for a test that walks every case and asserts this.
enum ValidationError: Error, Equatable, Hashable, Sendable, CaseIterable {

    /// A name field was empty after trimming whitespace.
    case emptyName

    /// A name field exceeded `ValidationRules.maxNameLength` after trimming.
    case nameTooLong

    /// An amount that must be strictly positive (a transaction, or a
    /// recurring rule's per-occurrence amount) was zero or negative.
    case nonPositiveAmount

    /// An amount exceeded `ValidationRules.maxAmountMinorUnits` in magnitude.
    case amountTooLarge

    /// A field that must not be negative (a budget's optional `totalLimit`)
    /// was negative.
    case negativeAmount

    /// A transaction draft had no `accountID`.
    case missingAccount

    /// A transaction draft had no `categoryID`.
    case missingCategory

    /// A transaction's category does not permit the transaction's
    /// `TransactionKind` -- e.g. an income entry tagged with an
    /// expense-only category. See `CategoryKind.allows(_:)`.
    case categoryKindMismatch

    /// A date fell more than `ValidationRules.maxFutureDays` after the
    /// injected `now`.
    case dateTooFarInFuture

    /// A date fell more than `ValidationRules.maxPastYears` before the
    /// injected `now`.
    case dateTooFarInPast

    /// A colour string was not `#RRGGBB` or `#RRGGBBAA`.
    case invalidColorHex

    /// A symbol name field was empty.
    case emptySymbolName

    /// A currency code was not exactly three uppercase ASCII letters.
    case invalidCurrencyCode

    /// A budget's `endMonth` fell before its `startMonth`.
    case budgetEndBeforeStart

    /// A budget had no per-category limits.
    case noBudgetLimits

    /// Two or more of a budget's limits shared the same category.
    case duplicateBudgetLimitCategory

    /// One of a budget's per-category limits was negative.
    case negativeLimit

    /// A recurring rule's `endDate` fell before its `anchorDate`.
    case recurringEndBeforeAnchor

    /// The text this app is willing to put in front of a person.
    var message: String {
        switch self {
        case .emptyName:
            return "Enter a name."
        case .nameTooLong:
            return "Shorten the name — it's too long."
        case .nonPositiveAmount:
            return "Enter an amount greater than zero."
        case .amountTooLarge:
            return "Enter a smaller amount."
        case .negativeAmount:
            return "This amount can't be negative."
        case .missingAccount:
            return "Choose an account."
        case .missingCategory:
            return "Choose a category."
        case .categoryKindMismatch:
            return "This category can't be used for this kind of entry."
        case .dateTooFarInFuture:
            return "Choose a date that isn't so far in the future."
        case .dateTooFarInPast:
            return "Choose a date that isn't so far in the past."
        case .invalidColorHex:
            return "Choose a valid color."
        case .emptySymbolName:
            return "Choose an icon."
        case .invalidCurrencyCode:
            return "Enter a valid three-letter currency code, like USD."
        case .budgetEndBeforeStart:
            return "The end month can't come before the start month."
        case .noBudgetLimits:
            return "Add at least one category limit."
        case .duplicateBudgetLimitCategory:
            return "Each category can only have one limit."
        case .negativeLimit:
            return "This limit can't be negative."
        case .recurringEndBeforeAnchor:
            return "The end date can't come before the start date."
        }
    }
}
