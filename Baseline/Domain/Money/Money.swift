import Foundation

/// A monetary amount stored as an exact count of minor currency units
/// (cents, for a 2-decimal currency), never as `Double` or `Decimal`.
///
/// ## Why integer minor units and not `Decimal`
/// `Decimal` looks like the "correct" type for money, but it is unsafe for
/// this app for two concrete reasons:
///
/// 1. **Equality breaks across persistence.** A `Decimal` round-tripped
///    through SwiftData can compare unequal to an identically-valued
///    `Decimal` built directly in code: both represent the same magnitude
///    but with a different internal mantissa/exponent representation, and
///    `Decimal`'s `==` is exact-representation equality, not numeric
///    equality of the *stored* form after a save/reload cycle. An Apple DTS
///    engineer has confirmed this is expected `Decimal` behavior, not a
///    SwiftData bug. For a budgeting app this silently breaks equality,
///    dedupe, and reconciliation logic -- exactly the bugs a finance app
///    cannot ship with.
/// 2. **`Decimal` is not safe inside SwiftData `#Predicate`.** `Int` is.
///    Since this type has to be filterable/sortable in predicates, `Int` is
///    the only safe underlying storage.
///
/// `Double` is never used for money anywhere in this codebase: binary
/// floating point cannot represent most decimal fractions exactly, so
/// repeated addition/subtraction accumulates rounding error (see
/// `MoneyTests` for a test that demonstrates the property `Double` would
/// fail).
///
/// ## Sign convention
/// A `Money` value is always a **non-negative magnitude**. There is no such
/// thing as a "negative" `Money` produced by user input -- direction
/// (expense vs. income) is expressed separately by `TransactionKind`, never
/// by the sign of the stored amount. This removes a whole class of "did the
/// user mean -50 for an expense, or did they mean +50?" ambiguity, and it
/// reduces amount validation to a single `>= 0` check. Arithmetic on
/// `Money` (see `MoneyArithmetic.swift`) can still produce values that a
/// caller *treats* as negative for display (e.g. a running balance), which
/// is why `negated`, `magnitude`, and `isNegative` exist -- but nothing in
/// this type stops a caller from building a value that represents a debit;
/// it is the call sites (validation on user-entered amounts) that enforce
/// non-negativity where it matters.
struct Money: Hashable, Codable, Sendable {
    /// Number of decimal places per major unit, expressed so call sites
    /// never hardcode `100`. Phase 2 currencies need `scale == 0` (JPY) or
    /// `scale == 3` (KWD); every computation here is written in terms of
    /// this constant rather than a literal multiplier so that future work
    /// only has to change this one value plus the currency-aware call
    /// sites, not every arithmetic expression in the codebase.
    static let scale: Int = 2

    /// The exact amount, in minor units (e.g. cents for `scale == 2`).
    /// Always `>= 0`; see the sign convention discussion above.
    let minorUnits: Int

    /// Creates a `Money` value from a raw minor-unit count.
    init(minorUnits: Int) {
        self.minorUnits = minorUnits
    }

    /// The additive identity: zero of any currency.
    static let zero = Money(minorUnits: 0)

    /// `true` when this value represents no money at all.
    var isZero: Bool {
        minorUnits == 0
    }

    /// `true` when the stored minor units are negative. Per the sign
    /// convention this should not occur for user-entered amounts, but the
    /// property exists because arithmetic results (e.g. balances) may be
    /// negative and callers need to branch on that.
    var isNegative: Bool {
        minorUnits < 0
    }

    /// The value with its sign flipped. `negated` applied twice returns the
    /// original value, and the negation of zero is zero.
    var negated: Money {
        Money(minorUnits: -minorUnits)
    }

    /// The absolute value: negative amounts become positive, zero stays
    /// zero, positive amounts are unchanged.
    var magnitude: Money {
        Money(minorUnits: Swift.abs(minorUnits))
    }

    /// The exact decimal representation, e.g. `Money(minorUnits: 123456)`
    /// (with `scale == 2`) becomes `1234.56`. Constructed via
    /// `Decimal(minorUnits) / pow(10, scale)`, which is exact for `Decimal`
    /// because both operands are exact integers/powers of ten -- this is
    /// the one place `Decimal` is safe to use, since we are only producing
    /// it for *display*, never persisting or comparing it.
    var decimalValue: Decimal {
        let divisor = Self.decimalScaleFactor
        return Decimal(minorUnits) / divisor
    }

    /// `10^scale` as a `Decimal`, computed once per access from the
    /// integer `scale` constant rather than a hardcoded literal.
    private static var decimalScaleFactor: Decimal {
        var result = Decimal(1)
        for _ in 0..<scale {
            result *= 10
        }
        return result
    }

    /// This value's proportion of `total`, as a `Double` in the caller's
    /// choice of units (0.25 for 25%, not 25.0). Deliberately returns
    /// exactly `0` rather than crashing or producing `NaN`/`infinity` when
    /// `total.isZero` -- a budgeting UI computing "percent of budget used"
    /// must be able to call this before a budget has any money in it at
    /// all.
    func fraction(of total: Money) -> Double {
        guard !total.isZero else { return 0 }
        return Double(minorUnits) / Double(total.minorUnits)
    }

    /// Sums a collection of `Money` values, returning `.zero` for an empty
    /// collection.
    static func sum(_ values: [Money]) -> Money {
        Money(minorUnits: values.reduce(0) { $0 + $1.minorUnits })
    }
}
