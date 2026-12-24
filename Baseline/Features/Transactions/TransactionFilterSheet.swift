import SwiftUI

/// The sheet behind the ledger's Filters button: direction, accounts and
/// categories.
///
/// ## Why it edits the criteria in place
/// The sheet is handed a `Binding<TransactionFilterCriteria>` rather than its own
/// working copy plus an Apply button. Every control here narrows a list the user
/// can see the moment they dismiss, and there is nothing destructive to confirm,
/// so a staged copy would only add a way for the sheet and the ledger to
/// disagree. "Clear all" is the undo.
///
/// ## Why search text is not edited here
/// `criteria.searchText` is the same field the ledger's own search bar writes, and
/// two controls bound to one string in two places is a way to lose what somebody
/// typed. The sheet leaves it alone; Clear all resets it along with everything
/// else, which is what "clear" is asked for.
///
/// ## Why amount bounds and the date range are absent
/// `TransactionFilterCriteria` carries `minAmount`, `maxAmount` and `dateRange`,
/// and none of the three has a control here. They need a numeric entry field and
/// a range picker respectively, and both are worth designing properly rather than
/// wedging into the first pass of a filter sheet — the criteria type supports them
/// whenever that happens, and nothing here has to change to add them.
struct TransactionFilterSheet: View {

    @Binding private var criteria: TransactionFilterCriteria

    private let accounts: [AccountSnapshot]
    private let categories: [CategorySnapshot]

    @Environment(\.dismiss) private var dismiss

    init(
        criteria: Binding<TransactionFilterCriteria>,
        accounts: [AccountSnapshot],
        categories: [CategorySnapshot]
    ) {
        self._criteria = criteria
        self.accounts = accounts
        self.categories = categories
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    directionSection
                    reconciledSection
                    accountSection
                    categorySection
                    clearButton
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
            }
            .background(Palette.canvas)
            .navigationTitle("Filters")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: - Sections

    private var directionSection: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SectionHeader(title: "Direction", subtitle: "Money out, money in, or both")
            ScopeSelector(titles: ["Both", "Out", "In"], selectedIndex: directionIndex)
        }
    }

    private var reconciledSection: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SectionHeader(title: "Reconciled", subtitle: "Envelopes only count reconciled lines")
            ScopeSelector(titles: ["Both", "Not yet", "Reconciled"], selectedIndex: reconciledIndex)
        }
    }

    @ViewBuilder
    private var accountSection: some View {
        if !accounts.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(
                    title: "Accounts",
                    subtitle: accounts.count == 1 ? nil : "Tap to include; none selected means all"
                )
                chipRow {
                    ForEach(accounts) { account in
                        Button {
                            toggle(account.id, in: \.accountIDs)
                        } label: {
                            CategoryTag(
                                title: account.name,
                                symbolName: account.symbolName,
                                tint: LedgerStyle.tint(forHex: account.colorHex),
                                isSelected: criteria.accountIDs.contains(account.id)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var categorySection: some View {
        if !categories.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(
                    title: "Categories",
                    subtitle: "Tap to include; none selected means all"
                )
                chipRow {
                    ForEach(categories) { category in
                        Button {
                            toggle(category.id, in: \.categoryIDs)
                        } label: {
                            CategoryTag(
                                title: category.name,
                                symbolName: category.symbolName,
                                tint: LedgerStyle.tint(forHex: category.colorHex),
                                isSelected: criteria.categoryIDs.contains(category.id)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var clearButton: some View {
        Button("Clear all") {
            criteria = TransactionFilterCriteria()
        }
        .buttonStyle(QuietButtonStyle())
        .disabled(criteria.isEmpty)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Chips scroll sideways rather than wrapping.
    ///
    /// SwiftUI has no wrapping stack before `Layout`, and hand-rolling one means
    /// measuring text — a runtime-only failure mode on a project with no
    /// simulator to catch it in. A horizontal scroller is boring, correct at every
    /// Dynamic Type size, and never clips a name.
    private func chipRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.s) {
                content()
            }
            // Vertical padding leaves room for the chip borders, which a
            // scroll view otherwise clips at the top and bottom edge.
            .padding(.vertical, Spacing.hair)
        }
    }

    // MARK: - Bindings

    /// `ScopeSelector` speaks in indexes and the criteria speaks in a `Set`, so
    /// the two are bridged here rather than by widening either type. Index 0 is
    /// "both", which is the *empty* set — per `TransactionFilterCriteria`, an
    /// empty axis means unconstrained, never "match nothing".
    private var directionIndex: Binding<Int> {
        Binding(
            get: {
                if criteria.kinds == [.expense] { return 1 }
                if criteria.kinds == [.income] { return 2 }
                return 0
            },
            set: { newValue in
                switch newValue {
                case 1: criteria.kinds = [.expense]
                case 2: criteria.kinds = [.income]
                default: criteria.kinds = []
                }
            }
        )
    }

    /// "Both", "Not yet" or "Reconciled", as the criteria's optional flag.
    private var reconciledIndex: Binding<Int> {
        Binding(
            get: {
                switch criteria.reconciled {
                case .some(false): return 1
                case .some(true): return 2
                case .none: return 0
                }
            },
            set: { newValue in
                switch newValue {
                case 1: criteria.reconciled = false
                case 2: criteria.reconciled = true
                default: criteria.reconciled = nil
                }
            }
        )
    }

    /// Adds or removes `id` from one of the criteria's id sets.
    ///
    /// Takes a key path so the account and category chips share one
    /// implementation; both sets behave identically and writing it twice would
    /// only give the two a chance to drift.
    private func toggle(_ id: UUID, in keyPath: WritableKeyPath<TransactionFilterCriteria, Set<UUID>>) {
        var updated = criteria
        if updated[keyPath: keyPath].contains(id) {
            updated[keyPath: keyPath].remove(id)
        } else {
            updated[keyPath: keyPath].insert(id)
        }
        criteria = updated
    }
}

#Preview {
    TransactionFilterSheet(
        criteria: .constant(TransactionFilterCriteria(kinds: [.expense])),
        accounts: [AccountSnapshot(name: "Everyday", kind: .cash, symbolName: "banknote.fill", colorHex: "#0F5257")],
        categories: [CategorySnapshot(name: "Groceries", kind: .expense, symbolName: "cart.fill", colorHex: "#166E74")]
    )
    .preferredColorScheme(.dark)
}
