import Foundation
import SwiftData

/// The persisted form of a financial account (a wallet, checking account, or
/// card).
///
/// ## Dumb-record policy
/// Every `@Model` in this directory is a *storage* type and nothing else.
/// Stored properties are restricted to `UUID`, `String`, `Int`, `Int?`,
/// `Bool`, `Date` and `Date?`; enums are persisted as their `String` raw
/// values and money as `Int` minor units. No `Decimal`, no `Codable`
/// structs, no value arrays, no `Money`. The reasons are concrete:
///
/// * `Decimal` round-trips through SwiftData with a different internal
///   representation and then compares unequal to the value that was saved
///   (see `Money`'s doc comment), and it is not safe inside `#Predicate`.
/// * Enum-typed properties cannot be filtered or sorted by `#Predicate`.
///   Some spellings compile and then trap at runtime with "Unexpected type
///   for Expansion", and there are reports of a predicate working in the
///   Simulator and crashing on device. Storing the raw `String` and exposing
///   a *computed* enum sidesteps that entirely: predicates always reference
///   `kindRaw`, never `kind`.
/// * Business logic (balances, budget progress, recurrence math) lives in
///   `Baseline/Domain` operating on plain snapshot value types, so it stays
///   testable without a persistence stack. Nothing here computes money.
///
/// ## Why no `@Attribute(.unique)`
/// Uniqueness comes from freshly generated `UUID`s, never from
/// `@Attribute(.unique)`. Unique attributes are incompatible with CloudKit
/// sync, so adopting one now would force a migration across the entire
/// installed base the day sync is switched on.
///
/// ## Relationship shape
/// `AccountRecord` is the *parent* side of both of its relationships, so it
/// is the only side that carries `@Relationship` and the only side that
/// names `inverse:`. The child side (`TransactionRecord.account`,
/// `RecurringRuleRecord.account`) is a plain unannotated `var`. Declaring
/// `inverse:` on both ends is a compile error.
///
/// Both delete rules are `.nullify`: deleting an account must never delete
/// the user's financial history or their recurring rules. The orphaned rows
/// keep their denormalized `currencyCode` and remain readable.
@Model
final class AccountRecord {
    /// Stable identity, generated on creation and shared with
    /// `AccountSnapshot.id` once mapped.
    var id: UUID = UUID()

    /// User-facing account name, e.g. "Checking" or "Visa".
    var name: String = ""

    /// `AccountKind.rawValue`. Always the property a predicate or sort
    /// descriptor references; read and write it through `kind` in app code.
    var kindRaw: String = AccountKind.cash.rawValue

    /// The balance this account is presumed to hold before any transaction
    /// history is folded in, in minor currency units. Balances themselves
    /// are never stored: they are recomputed on demand from this value plus
    /// every transaction's signed amount.
    var openingBalanceMinorUnits: Int = 0

    /// ISO 4217 currency code this account's balances are denominated in.
    var currencyCode: String = "USD"

    /// SF Symbol name used for list and detail display.
    var symbolName: String = "banknote.fill"

    /// Display color as a hex string, parsed by `HexColor` in the design
    /// system layer.
    var colorHex: String = "#0F5257"

    /// User-controlled manual ordering within account lists. Lower sorts
    /// first.
    var sortIndex: Int = 0

    /// `true` once the user archives this account. Archived accounts are
    /// hidden from new-transaction pickers but remain visible in historical
    /// reports.
    var isArchived: Bool = false

    /// Creation timestamp, used as a stable tiebreaker when `sortIndex`
    /// values collide.
    var createdAt: Date = Date()

    /// Every transaction posted against this account.
    ///
    /// Optional, as every to-many relationship in this schema is:
    /// non-optional SwiftData collections are a known crash source and a
    /// CloudKit blocker.
    @Relationship(deleteRule: .nullify, inverse: \TransactionRecord.account)
    var transactions: [TransactionRecord]? = nil

    /// Every recurring rule that posts against this account.
    @Relationship(deleteRule: .nullify, inverse: \RecurringRuleRecord.account)
    var recurringRules: [RecurringRuleRecord]? = nil

    /// Creates an account row.
    ///
    /// SwiftData generates no usable memberwise initializer, so every model
    /// here declares one explicitly with a default for every parameter.
    ///
    /// Relationships are deliberately *not* initializer parameters. A
    /// relationship established before the new object is inserted into a
    /// `ModelContext` can trap with "illegal attempt to establish a
    /// relationship between objects in different contexts"; the repository
    /// layer inserts first, then assigns.
    init(
        id: UUID = UUID(),
        name: String = "",
        kindRaw: String = AccountKind.cash.rawValue,
        openingBalanceMinorUnits: Int = 0,
        currencyCode: String = "USD",
        symbolName: String = "banknote.fill",
        colorHex: String = "#0F5257",
        sortIndex: Int = 0,
        isArchived: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.kindRaw = kindRaw
        self.openingBalanceMinorUnits = openingBalanceMinorUnits
        self.currencyCode = currencyCode
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.sortIndex = sortIndex
        self.isArchived = isArchived
        self.createdAt = createdAt
    }

    /// `kindRaw` bridged to its enum. Computed, therefore not persisted and
    /// invisible to SwiftData: never reference this from a `#Predicate` or a
    /// `SortDescriptor`, only `kindRaw`.
    ///
    /// An unrecognized raw value (possible only if a future build removes a
    /// case) falls back to `.cash` rather than trapping, so one bad row can
    /// never crash an account list.
    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? .cash }
        set { kindRaw = newValue.rawValue }
    }

    /// `transactions` with its optionality unwrapped, for call sites that
    /// only want to iterate. Pure optional-unwrapping, no logic.
    var transactionsList: [TransactionRecord] {
        transactions ?? []
    }

    /// `recurringRules` with its optionality unwrapped.
    var recurringRulesList: [RecurringRuleRecord] {
        recurringRules ?? []
    }
}
