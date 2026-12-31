import Foundation

/// The axes a transaction list/search screen can filter by, any of which may
/// be left unconstrained.
///
/// Every property's "empty" value -- an empty set, `nil`, or an empty
/// string -- means "do not filter on this axis at all", never "match
/// nothing". `TransactionFilter` ANDs every constrained axis together; see
/// its doc comment for how each axis is evaluated.
struct TransactionFilterCriteria: Equatable, Sendable {
    /// Keep only transactions whose `accountID` is in this set. Empty means
    /// no account constraint.
    var accountIDs: Set<UUID>

    /// Keep only transactions whose `categoryID` is in this set. Empty means
    /// no category constraint.
    var categoryIDs: Set<UUID>

    /// Keep only transactions whose `kind` is in this set. Empty means no
    /// kind constraint (both expense and income pass).
    var kinds: Set<TransactionKind>

    /// Keep only transactions whose `amount` is `>= minAmount`, inclusive of
    /// the bound itself. `nil` means no lower bound.
    var minAmount: Money?

    /// Keep only transactions whose `amount` is `<= maxAmount`, inclusive of
    /// the bound itself. `nil` means no upper bound.
    var maxAmount: Money?

    /// Keep only transactions whose `date` falls within this half-open
    /// range. `nil` means no date constraint.
    var dateRange: DateRange?

    /// Case- and diacritic-insensitive substring match against `note` or
    /// `payee`. An empty string means no search constraint.
    var searchText: String

    /// `false` shows only lines not yet reconciled, `true` only reconciled
    /// ones, `nil` both.
    var reconciled: Bool?

    init(
        accountIDs: Set<UUID> = [],
        categoryIDs: Set<UUID> = [],
        kinds: Set<TransactionKind> = [],
        minAmount: Money? = nil,
        maxAmount: Money? = nil,
        dateRange: DateRange? = nil,
        searchText: String = "",
        reconciled: Bool? = nil
    ) {
        self.accountIDs = accountIDs
        self.categoryIDs = categoryIDs
        self.kinds = kinds
        self.minAmount = minAmount
        self.maxAmount = maxAmount
        self.dateRange = dateRange
        self.searchText = searchText
        self.reconciled = reconciled
    }

    /// `true` when every axis above is unconstrained, i.e. applying this
    /// criteria set would keep every transaction it is given, unchanged.
    var isEmpty: Bool {
        accountIDs.isEmpty
            && categoryIDs.isEmpty
            && kinds.isEmpty
            && minAmount == nil
            && maxAmount == nil
            && dateRange == nil
            && searchText.isEmpty
            && reconciled == nil
    }
}
