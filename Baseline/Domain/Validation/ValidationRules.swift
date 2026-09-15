import Foundation

/// Named limits and small syntax checks shared by every draft validator in
/// this directory.
///
/// ## Why these live in one file
/// A budgeting app's validation rules are the kind of thing a designer
/// revisits ("actually, let's allow two years back, not fifty") long after
/// the code that reads them was written. Centralizing the numbers -- rather
/// than letting `60`, `99_999_999_99`, `365` and `50` recur as unexplained
/// literals across five validator files -- means that revisit touches one
/// place, and every call site's intent is a named constant instead of a
/// magic number a reader has to reverse-engineer.
///
/// The two syntax checks (`isValidColorHex`, `isValidCurrencyCode`) are here
/// for the same reason: `AccountDraftValidator`, `CategoryDraftValidator`
/// and `BudgetDraftValidator` all need the identical hex check, and
/// `AccountDraftValidator` needs the currency check. Defining each once here
/// means there is exactly one definition of "valid hex string" in the
/// domain layer to keep in sync, rather than three copies that could drift.
enum ValidationRules {

    /// The longest a user-facing name (account, category, budget, recurring
    /// rule) may be, measured on the *trimmed* value -- see `nameErrors(for:)`.
    /// Generous enough for "Emergency Fund - Joint Savings" while keeping a
    /// list row or picker from having to truncate mid-word on the smallest
    /// supported screen.
    static let maxNameLength = 60

    /// The largest magnitude, in minor units, any single `Money` amount a
    /// user enters may have -- $99,999,999.99. Nothing a personal or small
    /// household budget needs should ever exceed this, and capping it turns
    /// a stray extra digit (a $1,000,000.00 "coffee") into a caught error
    /// instead of a total that is silently wrong by six orders of magnitude.
    static let maxAmountMinorUnits = 99_999_999_99

    /// How many days into the future a transaction's `date` may fall,
    /// relative to an injected `now`. This app is a ledger of what happened
    /// and what is firmly scheduled, not an open-ended planning tool: a full
    /// year of lead time comfortably covers a scheduled bill or a post-dated
    /// cheque without accepting an arbitrary "someday" entry that can never
    /// settle.
    static let maxFutureDays = 365

    /// How many years into the past a transaction's `date` may reach,
    /// relative to an injected `now`. Generous enough to back-fill an old
    /// paper ledger, while still catching a typo'd year (`1901` instead of
    /// `2019`) rather than letting it silently distort a lifetime total.
    static let maxPastYears = 50

    /// The errors, if any, for using `name` as a user-facing name.
    ///
    /// Trims `name` before checking emptiness and length -- a name of only
    /// spaces is not a name, and leading/trailing whitespace should never
    /// count toward the length limit. This function only *checks* the
    /// trimmed value; it does not mutate the draft that owns `name`. Every
    /// editor that constructs a draft from a text field is responsible for
    /// assigning `name.trimmingCharacters(in: .whitespacesAndNewlines)` back
    /// onto the draft before handing it to a service, so the value that is
    /// actually persisted is the same one that was validated here.
    static func nameErrors(for name: String) -> [ValidationError] {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var errors: [ValidationError] = []
        if trimmed.isEmpty {
            errors.append(.emptyName)
        }
        if trimmed.count > maxNameLength {
            errors.append(.nameTooLong)
        }
        return errors
    }

    /// Whether `hex` is a syntactically valid colour string.
    ///
    /// Accepts `#RRGGBB` and `#RRGGBBAA`, case-insensitively. The leading
    /// `#` is required -- not optional -- so there is exactly one accepted
    /// spelling throughout the app rather than two equivalent ones
    /// (`"0F5257"` and `"#0F5257"`) that every future comparison or seeded
    /// constant would have to normalize between. This is a syntax check
    /// only: it says nothing about how the string renders, which is
    /// `Baseline/DesignSystem/Support/HexColor`'s job and is deliberately
    /// not reused here -- that type is UIKit/SwiftUI-facing and the domain
    /// layer is Foundation-only.
    static func isValidColorHex(_ hex: String) -> Bool {
        guard hex.hasPrefix("#") else { return false }
        let digits = hex.dropFirst()
        guard digits.count == 6 || digits.count == 8 else { return false }
        return digits.allSatisfy { $0.isHexDigit }
    }

    /// Whether `code` is a syntactically valid ISO 4217 currency code.
    ///
    /// Requires exactly three uppercase ASCII letters. Lowercase is rejected
    /// rather than normalized to uppercase, and a wrong length is rejected
    /// rather than padded or truncated: silently correcting either would let
    /// a typo (`"usd"`, `"US"`, `"USDD"`) reach storage as if the user had
    /// typed it correctly, which is worse than asking them to fix it once.
    static func isValidCurrencyCode(_ code: String) -> Bool {
        guard code.count == 3 else { return false }
        return code.allSatisfy { $0.isASCII && $0.isLetter && $0.isUppercase }
    }
}
