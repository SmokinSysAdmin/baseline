import SwiftUI

/// The confirmation that stands between a user and a permanently deleted
/// account, and the screen that decides what happens to the money in it.
///
/// ## Why this sheet exists at all
/// `AccountRecord → TransactionRecord` is a `.nullify` relationship, so deleting an
/// account with no instruction leaves its transactions alive but unassigned.
/// Nothing is deleted — they keep their amounts, dates and categories, they render
/// as "Unassigned" in the ledger, and every date-filtered figure (this month's
/// income and spending, the insights screen, budget progress) still counts them.
/// What they stop being part of is any *per-account* balance:
/// `AccountBalanceCalculator` folds account by account and has no account to fold
/// them into, so the home screen lists them on a separate "Unassigned" line
/// outside its net-worth totals rather than inside them. Either way the app would
/// be deciding something about the user's money for them, silently, when they are
/// least likely to notice. `AccountService.delete(_:strategy:)` therefore
/// *requires* a strategy, and this is where the user supplies it. Money is never
/// quietly orphaned.
///
/// ## Archiving is the primary path; this is the escape hatch
/// Archiving hides an account from every picker so it stops accepting new entries,
/// while its balance and history stay in every total — which is what closing a bank
/// account actually means — and it is reversible, so a mis-tap costs nothing. Hence
/// "Hide it instead" sits *here*, inside the destructive sheet. Deleting is for an
/// account created by mistake whose history is noise.
///
/// ## Why the two outcomes are not equally easy to reach
/// Reassignment is the default and one confirmation away: it moves transactions,
/// so nothing is destroyed. Deleting them passes through a second, separate
/// confirmation naming how many entries will go — one tap is not a reasonable
/// amount of deliberation for destroying financial history that cannot come back.
/// When this is the only account there is nowhere to reassign to, so that option
/// is not offered at all rather than offered empty.
struct AccountDeleteSheet: View {

    /// The two dispositions, as a form control. Separate from
    /// `AccountDeleteStrategy` because reassignment needs a chosen destination
    /// before it can become one, and a half-filled strategy is not worth building.
    private enum Disposition: Hashable {
        case moveTransactions
        case deleteTransactions
    }

    private let account: AccountSnapshot
    private let affectedTransactionCount: Int
    private let reassignmentTargets: [AccountSnapshot]
    private let onArchiveInstead: () -> Void
    private let onDelete: (AccountDeleteStrategy) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var disposition: Disposition
    @State private var destinationID: UUID?
    @State private var isConfirmingTransactionDelete = false

    /// `affectedTransactionCount` is stated out loud in the copy — a consequence the
    /// user cannot see is not one they agreed to. An empty `reassignmentTargets`
    /// means this is the last account, so reassignment is not offered at all.
    /// `onArchiveInstead` is the safe way out; `onDelete` performs the delete with
    /// the strategy the user chose.
    init(
        account: AccountSnapshot,
        affectedTransactionCount: Int,
        reassignmentTargets: [AccountSnapshot],
        onArchiveInstead: @escaping () -> Void,
        onDelete: @escaping (AccountDeleteStrategy) -> Void
    ) {
        self.account = account
        self.affectedTransactionCount = affectedTransactionCount
        self.reassignmentTargets = reassignmentTargets
        self.onArchiveInstead = onArchiveInstead
        self.onDelete = onDelete
        // Seeded here rather than defaulted in the property declarations, because
        // both defaults depend on whether there is anywhere to move money to.
        _disposition = State(initialValue: reassignmentTargets.isEmpty ? .deleteTransactions : .moveTransactions)
        _destinationID = State(initialValue: reassignmentTargets.first?.id)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    summaryCard
                    if !reassignmentTargets.isEmpty {
                        dispositionCard
                    }
                    if disposition == .moveTransactions {
                        destinationCard
                    }
                    actions
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
            }
            .background(Palette.canvas)
            .navigationTitle("Delete account")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Keep it") { dismiss() }
                }
            }
            .confirmationDialog(
                "Delete \(entryCountPhrase) as well?",
                isPresented: $isConfirmingTransactionDelete,
                titleVisibility: .visible
            ) {
                Button("Delete the entries too", role: .destructive) {
                    onDelete(.deleteTransactions)
                    dismiss()
                }
                Button("Go back", role: .cancel) {}
            } message: {
                Text("They leave every total and report for good. There is no undo, and no export is taken first.")
            }
        }
    }

    private var summaryCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                header
                Text(consequenceText)
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var header: some View {
        HStack(spacing: Spacing.m) {
            SymbolBadge(
                symbolName: account.symbolName,
                tint: LedgerStyle.tint(forHex: account.colorHex),
                size: .large
            )

            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text(account.name)
                    .font(Typography.titleL)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(2)

                Text("\(account.kind.displayName) · \(account.currencyCode)")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
            }
        }
    }

    private var dispositionCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("What happens to \(entryCountPhrase)")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textSecondary)

                choice(
                    .moveTransactions,
                    title: "Move them to another account",
                    detail: "They keep their amounts, dates and categories, and every total stays the same."
                )

                Rectangle().fill(Palette.hairline).frame(height: Spacing.hairlineWidth)

                choice(
                    .deleteTransactions,
                    title: "Delete them with the account",
                    detail: "They are removed from every total and report. This cannot be undone."
                )
            }
        }
    }

    private var destinationCard: some View {
        SurfaceCard(padding: Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Move them to")
                    .padding(.horizontal, Spacing.m)

                ForEach(reassignmentTargets) { target in
                    TransactionPickerRow(
                        title: target.name,
                        detail: targetDetail(for: target),
                        symbolName: target.symbolName,
                        tint: LedgerStyle.tint(forHex: target.colorHex),
                        isSelected: target.id == destinationID
                    ) {
                        destinationID = target.id
                    }
                    .padding(.horizontal, Spacing.m)
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: Spacing.m) {
            Button("Hide it instead") {
                onArchiveInstead()
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())

            Button(deleteButtonTitle) { attemptDelete() }
                .buttonStyle(QuietButtonStyle(destructive: true))
                .disabled(!canDelete)
        }
    }

    /// One radio-style row. Tappable rows rather than a `Picker`, so each option
    /// carries a sentence about what it does to the money — the point of the screen.
    private func choice(_ value: Disposition, title: String, detail: String) -> some View {
        Button {
            disposition = value
        } label: {
            HStack(alignment: .top, spacing: Spacing.m) {
                Image(systemName: IconCatalog.resolved(disposition == value ? "checkmark" : "chevron.right"))
                    .font(Typography.caption)
                    .foregroundStyle(disposition == value ? Palette.accent : Palette.textTertiary)
                    .frame(width: Spacing.l)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(title)
                        .font(Typography.titleM)
                        .foregroundStyle(Palette.textPrimary)
                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(minHeight: Spacing.rowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(disposition == value ? [.isButton, .isSelected] : [.isButton])
    }

    /// "no entries" / "1 entry" / "14 entries" — a count the user can check against
    /// what they expect before agreeing to anything.
    private var entryCountPhrase: String {
        switch affectedTransactionCount {
        case 0: return "no entries"
        case 1: return "1 entry"
        default: return "\(affectedTransactionCount) entries"
        }
    }

    private var deleteButtonTitle: String {
        disposition == .deleteTransactions ? "Delete account and entries" : "Delete account, keep entries"
    }

    private var consequenceText: String {
        if affectedTransactionCount == 0 {
            return "Nothing is filed against this account yet, so deleting it affects no entries. Hiding it keeps it out of the way instead."
        } else if reassignmentTargets.isEmpty {
            return "This is your only account, so there is nowhere to move its \(entryCountPhrase) to. Deleting it deletes them with it. Hiding it keeps every figure intact."
        }
        return "There are \(entryCountPhrase) filed against this account. Choose where that money goes before it is deleted — nothing is removed until you say so."
    }

    // MARK: - Actions

    /// Reassignment needs a destination to be legal — there is nothing to send the
    /// money to without one.
    private var canDelete: Bool {
        disposition == .deleteTransactions || destinationID != nil
    }

    private func attemptDelete() {
        switch disposition {
        case .moveTransactions:
            guard let destinationID else { return }
            onDelete(.reassign(to: destinationID))
            dismiss()

        case .deleteTransactions:
            // The second gate. Nothing is destroyed on this tap.
            isConfirmingTransactionDelete = true
        }
    }

    /// The service re-stamps each moved transaction with the destination's
    /// currency, so a cross-currency move changes what the entries are
    /// denominated in. That is worth saying before it happens.
    private func targetDetail(for target: AccountSnapshot) -> String? {
        guard target.currencyCode != account.currencyCode else {
            return target.isArchived ? "Hidden" : nil
        }
        return "Entries become \(target.currencyCode)"
    }
}

#Preview {
    AccountDeleteSheet(
        account: AccountSnapshot(name: "Visa", kind: .card, symbolName: "creditcard.fill"),
        affectedTransactionCount: 14,
        reassignmentTargets: [AccountSnapshot(name: "Everyday", kind: .cash, symbolName: "banknote.fill")],
        onArchiveInstead: {},
        onDelete: { _ in }
    )
    .preferredColorScheme(.dark)
}
