import SwiftUI

/// The category chooser the editor raises as a sheet.
///
/// ## Why it is handed a list instead of loading one
/// The list it shows is not "every category" — it is "every category that may tag
/// an entry of the kind currently being edited", which is a rule
/// ``TransactionEditorViewModel`` owns and tests cover. A picker that fetched for
/// itself would have to duplicate that filter, and the duplicate is exactly the
/// kind that goes stale: the day the rule changes, the screen that enforces it and
/// the screen that offers the choices disagree, and the user gets a category the
/// validator then rejects.
///
/// ## Why selection is a callback and not a `Binding`
/// Choosing a category has a side effect beyond writing an id — the editor may
/// have to clear other state — and a `Binding` hides that behind an assignment.
/// A closure makes the call explicit and keeps this view free of any opinion
/// about what happens next.
struct CategoryPickerView: View {

    private let categories: [CategorySnapshot]
    private let selectedID: UUID?
    private let onSelect: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    init(
        categories: [CategorySnapshot],
        selectedID: UUID?,
        onSelect: @escaping (UUID) -> Void
    ) {
        self.categories = categories
        self.selectedID = selectedID
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            listContent
                .navigationTitle("Category")
                .searchable(text: $searchText, prompt: "Search categories")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }

    @ViewBuilder
    private var listContent: some View {
        if visibleCategories.isEmpty {
            EmptyStateView(
                symbolName: "tag.fill",
                title: "No categories to pick",
                message: "Nothing here matches, or no category allows this kind of entry yet. You can add one in Settings."
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.canvas)
        } else {
            List(visibleCategories) { category in
                TransactionPickerRow(
                    title: category.name,
                    detail: category.kind == .both ? "Either direction" : nil,
                    symbolName: category.symbolName,
                    tint: LedgerStyle.tint(forHex: category.colorHex),
                    isSelected: category.id == selectedID
                ) {
                    onSelect(category.id)
                    dismiss()
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.canvas)
        }
    }

    /// Unarchived only — archived categories are excluded again here rather than
    /// trusted to have been filtered upstream, because this view cannot tell
    /// where its list came from and an archived option is never selectable.
    private var visibleCategories: [CategorySnapshot] {
        categories
            .filter { !$0.isArchived }
            .filter { TransactionPickerSearch.matches($0.name, query: searchText) }
    }
}

/// Case- and diacritic-insensitive name matching for the two pickers.
///
/// Mirrors `TransactionFilter`'s own search comparison deliberately: a user who
/// types "cafe" in the ledger's search field and finds "Café" must find it here
/// too. `String.range(of:options:)` does that with Foundation's locale-aware
/// search, which is not the same thing as `lowercased().contains(_:)` — that only
/// folds case and leaves the accent in place.
enum TransactionPickerSearch {

    static func matches(_ value: String, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return value.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

/// One selectable row, shared by the category and account pickers.
///
/// A plain `Button` rather than a `NavigationLink` or a `List` selection binding:
/// choosing an option here dismisses the sheet, which is neither a navigation nor
/// a persistent selection.
struct TransactionPickerRow: View {

    private let title: String
    private let detail: String?
    private let symbolName: String
    private let tint: Color
    private let isSelected: Bool
    private let onTap: () -> Void

    init(
        title: String,
        detail: String? = nil,
        symbolName: String,
        tint: Color,
        isSelected: Bool,
        onTap: @escaping () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.symbolName = symbolName
        self.tint = tint
        self.isSelected = isSelected
        self.onTap = onTap
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: Spacing.m) {
                SymbolBadge(symbolName: symbolName, tint: tint)

                VStack(alignment: .leading, spacing: Spacing.hair) {
                    Text(title)
                        .font(Typography.titleM)
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)

                    if let detail {
                        Text(detail)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.textTertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: Spacing.s)

                if isSelected {
                    Image(systemName: IconCatalog.resolved("checkmark"))
                        .font(Typography.label)
                        .foregroundStyle(Palette.accent)
                }
            }
            .frame(minHeight: Spacing.rowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Palette.canvas)
        .listRowSeparator(.hidden)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}

#Preview {
    CategoryPickerView(
        categories: [
            CategorySnapshot(name: "Groceries", kind: .expense, symbolName: "cart.fill", colorHex: "#166E74"),
            CategorySnapshot(name: "Transfers", kind: .both, symbolName: "arrow.triangle.2.circlepath")
        ],
        selectedID: nil,
        onSelect: { _ in }
    )
    .preferredColorScheme(.dark)
}
