import Foundation

/// Calculator-style accumulator for entering a `Money` amount one digit at
/// a time, the way a phone's numeric keypad works: each new digit is
/// appended on the right and existing digits shift left, so typing "1",
/// "2", "5", "0" produces $12.50 -- not the digits concatenated as separate
/// dollar amounts.
///
/// This deliberately avoids ever parsing a locale-specific decimal
/// separator (a "." vs "," bug class that is easy to get wrong): there is
/// no decimal point in the raw input at all, only digits, and the position
/// of the implied decimal point is derived from `Money.scale` when
/// producing `displayText`.
struct MoneyInputBuffer: Equatable {
    /// Maximum number of digits the buffer will accept. Twelve digits at
    /// `Money.scale == 2` allows amounts up to $9,999,999,999.99, far past
    /// any realistic personal-finance entry, and keeps `money` safely
    /// inside `Int` range on every platform this app ships to.
    static let maxDigitCount = 12

    /// The raw digits typed so far, most-recently-typed digit last. Never
    /// contains anything but the ASCII characters `"0"`...`"9"`, and never
    /// exceeds `maxDigitCount` characters. Leading zeros (e.g. `"007"`) are
    /// kept as typed rather than stripped -- `money` and `displayText` are
    /// both derived from the buffer's *numeric* value, so leading zeros
    /// never distort either.
    private(set) var digits: String = ""

    /// Appends a single digit (`0...9`) to the buffer. Any value outside
    /// that range is silently ignored, as is any digit typed once
    /// `maxDigitCount` has already been reached.
    mutating func append(digit: Int) {
        guard (0...9).contains(digit) else { return }
        guard digits.count < Self.maxDigitCount else { return }
        digits.append(Character(String(digit)))
    }

    /// Removes the most recently typed digit. A no-op on an empty buffer.
    mutating func deleteLast() {
        guard !digits.isEmpty else { return }
        digits.removeLast()
    }

    /// Resets the buffer to empty, equivalent to a freshly-initialized
    /// `MoneyInputBuffer()`.
    mutating func clear() {
        digits = ""
    }

    /// The amount represented by the digits typed so far. An empty buffer
    /// represents zero. `Int(digits)` is always well-formed here because
    /// `digits` only ever contains ASCII decimal characters appended by
    /// `append(digit:)`.
    var money: Money {
        Money(minorUnits: Int(digits) ?? 0)
    }

    /// A plain decimal rendering of `money` with exactly `Money.scale`
    /// digits after the decimal point, e.g. `"12.50"` or `"0.05"`.
    ///
    /// This is deliberately locale- and currency-symbol-free: it exists for
    /// live-editing an input field, not for ledger display, which is
    /// `MoneyFormatter`'s job. Derived from `money.minorUnits` (the parsed
    /// numeric value) rather than from `digits` directly, so leading zeros
    /// in the raw typed digits never affect the rendered text.
    var displayText: String {
        let minorUnits = money.minorUnits
        let scale = Money.scale
        let sign = minorUnits < 0 ? "-" : ""
        let magnitude = String(abs(minorUnits))

        guard scale > 0 else { return "\(sign)\(magnitude)" }

        let paddingNeeded = max(0, scale + 1 - magnitude.count)
        let padded = String(repeating: "0", count: paddingNeeded) + magnitude
        let splitIndex = padded.index(padded.endIndex, offsetBy: -scale)
        let whole = padded[padded.startIndex..<splitIndex]
        let fraction = padded[splitIndex...]
        return "\(sign)\(whole).\(fraction)"
    }
}
