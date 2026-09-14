import Foundation

/// How the sign of a formatted `Money` amount should be rendered.
///
/// `Money` itself only ever stores a non-negative magnitude (see
/// `Money`'s doc comment); a sign is reintroduced here from the
/// accompanying `TransactionKind`, purely for display. A zero amount is
/// never signed regardless of style or kind -- "$0.00 as an expense" has no
/// meaningful direction to show, and showing a spurious "-$0.00" would be
/// confusing on a ledger row.
enum MoneySignStyle: Sendable {
    /// Always display the unsigned magnitude; direction is not reflected
    /// in the string at all, e.g. `"$12.50"` for both expense and income.
    case none
    /// Show `"+"` for income and `"-"` for expense: `"+$12.50"` / `"-$12.50"`.
    case alwaysShowPlus
    /// Show `"-"` for expense only; income has no prefix: `"$12.50"` / `"-$12.50"`.
    case minusOnly
}

/// Formats `Money` values for display, wrapping the stable-since-iOS-15
/// `Decimal.FormatStyle.Currency` API.
///
/// Takes an explicit `currencyCode` and `Locale` rather than reading
/// `Locale.current`, so callers -- and their tests -- get deterministic
/// output regardless of the device or simulator's region settings.
struct MoneyFormatter: Sendable {
    let currencyCode: String
    let locale: Locale
    let signStyle: MoneySignStyle

    init(currencyCode: String, locale: Locale, signStyle: MoneySignStyle = .minusOnly) {
        self.currencyCode = currencyCode
        self.locale = locale
        self.signStyle = signStyle
    }

    /// Formats `money` (a non-negative magnitude) as an amount of the
    /// given `kind`, applying `signStyle` to reintroduce direction for
    /// display.
    func string(for money: Money, kind: TransactionKind) -> String {
        switch signStyle {
        case .none:
            return currencyString(for: money.decimalValue)
        case .minusOnly:
            return currencyString(for: signedValue(for: money, kind: kind))
        case .alwaysShowPlus:
            let signed = signedValue(for: money, kind: kind)
            let formatted = currencyString(for: signed)
            return signed > 0 ? "+" + formatted : formatted
        }
    }

    /// The decimal value of `money`, negated when it is a non-zero
    /// expense. Zero is left untouched so the sign styles above never
    /// attach a prefix to "$0.00".
    private func signedValue(for money: Money, kind: TransactionKind) -> Decimal {
        guard !money.isZero else { return money.decimalValue }
        return kind == .expense ? -money.decimalValue : money.decimalValue
    }

    private func currencyString(for value: Decimal) -> String {
        value.formatted(.currency(code: currencyCode).locale(locale))
    }
}
