import Foundation
import SwiftUI

/// Hex string -> colour conversion, split into a *testable* parsing step and a
/// *thin* `Color` construction step.
///
/// Why the split: comparing two `Color` values for equality is unreliable
/// (`Color` is an opaque, lazily resolved box), so the only way to unit-test
/// this code is to expose the numeric components on their own.  `components(_:)`
/// is the part with logic in it and the part the tests assert on; everything
/// below it is a one-liner.
///
/// Deliberately **not** a `Color.init(hex:)` extension.  SwiftUI already ships
/// a family of `Color` initialisers, and adding another overload invites
/// ambiguity errors that are hard to read.  A named static function --
/// `Color.fromHex("#0F5257")` -- can never be ambiguous and is greppable.
enum HexColor {

    /// 8-bit RGBA components, exactly as they appeared in the string.
    ///
    /// Integers rather than `Double`s on purpose: tests can assert exact
    /// equality without worrying about floating point tolerance.
    struct RGBA: Equatable {
        let red: UInt8
        let green: UInt8
        let blue: UInt8
        let alpha: UInt8

        init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 0xFF) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }
    }

    /// The documented fallback for **every** unparseable input: opaque mid
    /// grey, `#808080`.
    ///
    /// Chosen over black (indistinguishable from a legitimately dark canvas,
    /// which is how asset-catalog failures hide for weeks) and over debug
    /// magenta (too easy to ship by accident).  Mid grey is visible in both
    /// colour schemes and obviously "unstyled" to anyone looking at it.
    static let fallback = RGBA(red: 0x80, green: 0x80, blue: 0x80, alpha: 0xFF)

    private static let hexDigits = Set("0123456789ABCDEF")

    /// Parses `#RRGGBB` or `#RRGGBBAA`.
    ///
    /// Tolerated: a missing `#`, lowercase digits, and surrounding whitespace.
    /// Rejected (returns `nil`, never traps): any other length, any character
    /// outside `0-9A-F`, and the empty string.
    ///
    /// Note the explicit digit check -- it is not redundant.  Swift's
    /// `UInt8("+1", radix: 16)` happily returns `1` because the integer
    /// initialisers accept a sign character, so `"#+1+2+3"` would otherwise
    /// parse as a valid colour.
    static func components(_ hex: String) -> RGBA? {
        var body = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if body.hasPrefix("#") {
            body.removeFirst()
        }

        guard body.count == 6 || body.count == 8 else { return nil }
        guard body.allSatisfy({ hexDigits.contains($0) }) else { return nil }

        let digits = Array(body)
        var values: [UInt8] = []
        values.reserveCapacity(4)
        var index = 0
        while index < digits.count {
            guard let value = UInt8(String(digits[index ... index + 1]), radix: 16) else {
                return nil
            }
            values.append(value)
            index += 2
        }

        guard values.count == 3 || values.count == 4 else { return nil }
        return RGBA(
            red: values[0],
            green: values[1],
            blue: values[2],
            alpha: values.count == 4 ? values[3] : 0xFF
        )
    }

    /// Non-optional parse: invalid input resolves to ``fallback``.
    static func componentsOrFallback(_ hex: String) -> RGBA {
        components(hex) ?? fallback
    }

    /// Non-optional `Color`: invalid input resolves to ``fallback``.
    static func color(_ hex: String) -> Color {
        let rgba = componentsOrFallback(hex)
        return Color(
            .sRGB,
            red: Double(rgba.red) / 255.0,
            green: Double(rgba.green) / 255.0,
            blue: Double(rgba.blue) / 255.0,
            opacity: Double(rgba.alpha) / 255.0
        )
    }
}

extension Color {

    /// Builds a colour from a hex string, falling back to opaque mid grey
    /// (`#808080`) on anything unparseable.  See ``HexColor``.
    static func fromHex(_ hex: String) -> Color {
        HexColor.color(hex)
    }
}
