import SwiftUI

/// The confirmation for deleting a category, and the screen that chooses where
/// its entries go.
///
/// ## Why a destination is required rather than optional
/// A category is referenced from three places — transactions, recurring rules and
/// budget limits — all with a `.nullify` delete rule, so deleting one without
/// instruction leaves all three dangling.
/// `CategoryService.delete(_:reassigningTo:)` handles that by re-pointing the
/// first two at a destination and defaulting to the seeded system category when it
/// is given `nil`. This sheet always shows which destination will be used, because
/// "where did my grocery spending go?" is a question the app should answer before
/// it is asked, not after.
///
/// The default is the system "Uncategorized" category, which is also the name a
/// transaction with no category already displays under (`CategoryMapper
/// .uncategorizedName`), so the safe choice is also the least surprising one.
///
/// ## Entries move; they never disappear
/// That is the whole message of this screen, and it is stated in plain words
/// rather than implied. Unlike ``AccountDeleteSheet``, there is no "delete the
/// entries too" option here at all: a category is a label, and losing a label is
/// no reason to lose the money it was attached to.
///
/// ## What is cleaned up rather than moved
/// Any budget limit that referenced this category is **deleted** by the service,
/// not re-pointed. Two limits for the same category in one budget is a state
/// nothing in the schema forbids and nothing in the UI can repair, so the service
/// removes them instead — see its doc comment for the full ordering. This sheet
/// says so, because a user who set a limit on this category will notice it gone.
struct CategoryDeleteSheet: View {

    private let category: CategorySnapshot
    private let affectedTransactionCount: Int
    private let reassignmentTargets: [CategorySnapshot]
    private let onArchiveInstead: () -> Void
    private let onDelete: (UUID?) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var destinationID: UUID?

    /// - Parameters:
    ///   - category: The category being deleted. Never a system one — the list does
    ///     not offer Delete for those, and the service refuses them.
    ///   - affectedTransactionCount: How many entries carry this label today.
    ///   - reassignmentTargets: Every other category, archived ones included.
    ///   - defaultTargetID: The seeded system category's id, used as the initial
    ///     selection. `nil` in a store older than the seeder, in which case the
    ///     first available target is preselected instead.
    ///   - onArchiveInstead: Hides the category rather than deleting it.
    ///   - onDelete: Performs the delete, moving everything to the chosen id.
    init(
        category: CategorySnapshot,
        affectedTransactionCount: Int,
        reassignmentTargets: [CategorySnapshot],
        defaultTargetID: UUID?,
        onArchiveInstead: @escaping () -> Void,
        onDelete: @escaping (UUID?) -> Void
    ) {
        self.category = category
        self.affectedTransactionCount = affectedTransactionCount
        self.reassignmentTargets = reassignmentTargets
        self.onArchiveInstead = onArchiveInstead
        self.onDelete = onDelete

        // Prefer the system fallback, but only if it is actually on offer; fall
        // back to the first target so the destination is never blank while a
        // target exists.
        let preferred = defaultTargetID.flatMap { id in
            reassignmentTargets.first { $0.id == id }?.id
        }
        _destinationID = State(initialValue: preferred ?? reassignmentTargets.first?.id)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    summaryCard
                    if reassignmentTargets.isEmpty {
                        noTargetsCard
                    } else {
                        destinationCard
                    }
                    actions
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
            }
            .background(Palette.canvas)
            .navigationTitle("Delete category")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Keep it") { dismiss() }
                }
            }
        }
    }

    // MARK: - Cards

    private var summaryCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.m) {
                    SymbolBadge(
                        symbolName: category.symbolName,
                        tint: LedgerStyle.tint(forHex: category.colorHex),
                        size: .large
                    )

                    VStack(alignment: .leading, spacing: Spacing.hair) {
                        Text(category.name)
                            .font(Typography.titleL)
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(2)

                        Text(category.kind.displayName)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.textTertiary)
                    }
                }

                Text(consequenceText)
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Any budget limit set on this category is removed with it. Your other limits are untouched.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var destinationCard: some View {
        SurfaceCard(padding: Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(
                    title: "Move entries to",
                    subtitle: "They keep their amounts and dates — only the label changes."
                )
                .padding(.horizontal, Spacing.m)

                ForEach(reassignmentTargets) { target in
                    TransactionPickerRow(
                        title: target.name,
                        detail: detail(for: target),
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

    /// The case where this is the last category standing.
    ///
    /// The service still copes — with no destination it falls through to the
    /// `.nullify` outcome and the entries display as "Uncategorized", the same name
    /// the seeded fallback uses — so the delete is allowed rather than blocked, and
    /// the outcome is spelled out instead.
    private var noTargetsCard: some View {
        SurfaceCard(accented: true) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Nowhere to move them")
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                Text("There is no other category to file these entries under, so they will show as \(CategoryMapper.uncategorizedName) until you add one. The money itself is untouched.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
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

            Button(deleteButtonTitle) {
                onDelete(destinationID)
                dismiss()
            }
            .buttonStyle(QuietButtonStyle(destructive: true))
        }
    }

    // MARK: - Copy

    private var entryCountPhrase: String {
        switch affectedTransactionCount {
        case 0: return "no entries"
        case 1: return "1 entry"
        default: return "\(affectedTransactionCount) entries"
        }
    }

    private var consequenceText: String {
        guard affectedTransactionCount > 0 else {
            return "Nothing is filed under this category yet. Hiding it keeps it out of your pickers without removing it; deleting it removes it for good."
        }
        return "\(entryCountPhrase.capitalizedFirst) carry this label. Deleting the category moves them to another one — nothing is removed from your ledger and no total changes."
    }

    private var deleteButtonTitle: String {
        destinationName.map { "Delete and move to \($0)" } ?? "Delete category"
    }

    private var destinationName: String? {
        guard let destinationID else { return nil }
        return reassignmentTargets.first { $0.id == destinationID }?.name
    }

    private func detail(for target: CategorySnapshot) -> String? {
        var parts: [String] = []
        if target.isSystem {
            parts.append("Built in")
        }
        if target.isArchived {
            parts.append("Hidden")
        }
        if target.kind != category.kind {
            parts.append("Used for \(target.kind.displayName.lowercased())")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private extension String {
    /// Capitalises only the first character, leaving the rest alone.
    ///
    /// `capitalized` would title-case every word, turning "14 entries" into
    /// "14 Entries" — and a count phrase built for the middle of a sentence has to
    /// be reusable at the start of one without shouting.
    var capitalizedFirst: String {
        guard let initial = first else { return self }
        return initial.uppercased() + String(dropFirst())
    }
}

#Preview {
    CategoryDeleteSheet(
        category: CategorySnapshot(name: "Takeout", kind: .expense, symbolName: "takeoutbag.and.cup.and.straw.fill"),
        affectedTransactionCount: 9,
        reassignmentTargets: [
            CategorySnapshot(name: "Uncategorized", kind: .both, symbolName: "tag.fill", isSystem: true),
            CategorySnapshot(name: "Groceries", kind: .expense, symbolName: "cart.fill")
        ],
        defaultTargetID: nil,
        onArchiveInstead: {},
        onDelete: { _ in }
    )
    .preferredColorScheme(.dark)
}
