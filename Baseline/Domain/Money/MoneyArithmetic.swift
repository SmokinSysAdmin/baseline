import Foundation

/// Arithmetic and ordering for `Money`, split into its own file so
/// `Money.swift` stays focused on the type's storage and documentation.
///
/// All operations are plain `Int` arithmetic on `minorUnits` -- exact by
/// construction, with no floating-point rounding involved anywhere.
extension Money: Comparable {
    /// Orders `Money` values the same way their minor-unit counts order,
    /// so negative amounts sort before zero, which sorts before positive
    /// amounts.
    static func < (lhs: Money, rhs: Money) -> Bool {
        lhs.minorUnits < rhs.minorUnits
    }

    /// Adds two amounts, e.g. combining line items into a subtotal.
    static func + (lhs: Money, rhs: Money) -> Money {
        Money(minorUnits: lhs.minorUnits + rhs.minorUnits)
    }

    /// Subtracts one amount from another. The result may be negative (for
    /// example, a running balance going into overdraft); `Money` does not
    /// clamp at zero.
    static func - (lhs: Money, rhs: Money) -> Money {
        Money(minorUnits: lhs.minorUnits - rhs.minorUnits)
    }

    /// Scales an amount by an integer multiplier, e.g. multiplying a unit
    /// price by a quantity. There is deliberately no `Money * Double`
    /// overload: scaling by a fractional factor would reintroduce the
    /// floating-point rounding this type exists to avoid.
    static func * (lhs: Money, rhs: Int) -> Money {
        Money(minorUnits: lhs.minorUnits * rhs)
    }
}
