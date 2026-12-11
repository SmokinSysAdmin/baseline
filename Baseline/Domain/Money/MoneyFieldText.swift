import Foundation

/// One money field's editable text, read the way people write amounts.
///
/// Typing `755` means 755.00 and `7.55` means 7.55. Either `.` or `,` is taken as
/// the decimal separator, whichever the keyboard offers, and only the first one
/// counts. Anything else is dropped as it is typed, and so are digits past the
/// currency's two decimals, so the text on screen is always exactly the amount
/// that will be saved.
///
/// Every amount in the app is typed through this and ``AmountField``, so an
/// amount reads the same in every screen, and the same as on the website.
struct MoneyFieldText: Equatable {

    /// Enough for the largest amount the validators accept, and then some; the
    /// validators give the message for anything too large.
    static let maxWholeDigits = 10

    private var typed: String

    /// Seeds the field from an existing amount: `755` for a whole amount,
    /// `755.50` otherwise.
    init(money: Money = .zero) {
        typed = money.isZero ? "" : Self.render(money.magnitude)
    }

    /// Empty while nothing has been typed, so a fresh field shows its prompt
    /// rather than a misleading `"0.00"`.
    var text: String {
        get { typed }
        set { typed = Self.sanitized(newValue) }
    }

    /// The amount typed so far. An empty field is zero, which for a budget limit is
    /// a legitimate "no spend allowed" envelope rather than an error.
    var money: Money {
        let parts = typed.split(separator: Self.separator(in: typed) ?? ".", omittingEmptySubsequences: false)
        let whole = Int(parts.first ?? "") ?? 0
        let fractionText = parts.count > 1 ? String(parts[1]) : ""
        let padded = fractionText.padding(toLength: Money.scale, withPad: "0", startingAt: 0)
        return Money(minorUnits: whole * Self.unit + (Int(padded) ?? 0))
    }

    private static var unit: Int {
        (0..<Money.scale).reduce(1) { value, _ in value * 10 }
    }

    private static func separator(in text: String) -> Character? {
        text.first { $0 == "." || $0 == "," }
    }

    static func sanitized(_ raw: String) -> String {
        var whole = ""
        var fraction = ""
        var separator: Character?
        for character in raw {
            if character == "." || character == "," {
                if separator == nil { separator = character }
            } else if character.isASCII, character.isWholeNumber {
                if separator == nil {
                    if whole.count < maxWholeDigits { whole.append(character) }
                } else if fraction.count < Money.scale {
                    fraction.append(character)
                }
            }
        }
        guard let separator else { return whole }
        return whole + String(separator) + fraction
    }

    private static func render(_ money: Money) -> String {
        let whole = money.minorUnits / unit
        let cents = money.minorUnits % unit
        guard cents != 0 else { return String(whole) }
        let fraction = String(cents)
        return "\(whole)." + String(repeating: "0", count: Money.scale - fraction.count) + fraction
    }
}
