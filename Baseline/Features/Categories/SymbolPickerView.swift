import SwiftUI

/// A sectioned, searchable grid of icons, raised as a sheet by both editors.
///
/// ## Why it takes groups instead of loading them
/// Accounts and categories draw from different halves of the allowlist —
/// `IconCatalog.accountGroups` offers wallets and banks,
/// `IconCatalog.categoryGroups` offers groceries and pets — and which of those is
/// right is the caller's business. Handing the groups in means one picker serves
/// both without an `enum` parameter that every future caller would have to
/// interpret.
///
/// ## Why only allowlisted symbols are offered
/// `Image(systemName:)` given a name that does not exist renders an empty
/// rectangle at runtime, with no build error and no diagnostic — and this project
/// is authored with no simulator to notice that in. A free-text SF Symbol field
/// would therefore be a blank-icon generator. Every name here comes from
/// ``IconCatalog``, which vouches for it, and the badge still passes each one
/// through `IconCatalog.resolved(_:)` on the way to the screen.
///
/// ## Why search matches the display name
/// The user is looking for "groceries", not for `cart.fill`. Matching goes
/// through `TransactionPickerSearch`, so a search here folds case and diacritics
/// exactly the way the ledger's search field does.
struct SymbolPickerView: View {

    private let title: String
    private let groups: [IconGroup]
    private let selectedSymbolName: String?
    private let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    /// - Parameters:
    ///   - title: Navigation title, e.g. "Account icon".
    ///   - groups: The allowlist to offer — `IconCatalog.accountGroups` or
    ///     `IconCatalog.categoryGroups`.
    ///   - selectedSymbolName: The current choice, marked in the grid.
    ///   - onSelect: Called with the chosen symbol name. A closure rather than a
    ///     `Binding` because choosing dismisses the sheet, which is a side effect
    ///     an assignment would hide.
    init(
        title: String,
        groups: [IconGroup],
        selectedSymbolName: String?,
        onSelect: @escaping (String) -> Void
    ) {
        self.title = title
        self.groups = groups
        self.selectedSymbolName = selectedSymbolName
        self.onSelect = onSelect
    }

    /// Fixed five-column layout: the cells are small and square, and a fixed
    /// count keeps every group's rows aligned with every other group's.
    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: Spacing.m),
        count: 5
    )

    var body: some View {
        NavigationStack {
            content
                .background(Palette.canvas)
                .navigationTitle(title)
                .searchable(text: $searchText, prompt: "Search icons")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if visibleGroups.isEmpty {
            EmptyStateView(
                symbolName: "magnifyingglass",
                title: "No icons match",
                message: "Try a plainer word — the icons are named for what they are, like coffee, fuel or salary."
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.l) {
                    ForEach(visibleGroups) { group in
                        VStack(alignment: .leading, spacing: Spacing.m) {
                            SectionHeader(title: group.title)

                            LazyVGrid(columns: columns, spacing: Spacing.m) {
                                ForEach(group.icons) { icon in
                                    cell(for: icon)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
            }
        }
    }

    private func cell(for icon: IconOption) -> some View {
        let isSelected = icon.symbolName == selectedSymbolName

        return Button {
            onSelect(icon.symbolName)
            dismiss()
        } label: {
            VStack(spacing: Spacing.xs) {
                SymbolBadge(
                    symbolName: icon.symbolName,
                    tint: isSelected ? Palette.accent : Palette.brand
                )

                Text(icon.displayName)
                    .font(Typography.caption)
                    .foregroundStyle(isSelected ? Palette.textPrimary : Palette.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.xs)
            .background(isSelected ? Palette.surfaceRaised : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(icon.displayName)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }

    /// The groups with their icons narrowed by the search text, dropping any
    /// group left with nothing in it so the sheet never shows an empty heading.
    private var visibleGroups: [IconGroup] {
        groups.compactMap { group -> IconGroup? in
            let matches = group.icons.filter {
                TransactionPickerSearch.matches($0.displayName, query: searchText)
            }
            guard !matches.isEmpty else { return nil }
            return IconGroup(title: group.title, icons: matches)
        }
    }
}

#Preview {
    SymbolPickerView(
        title: "Category icon",
        groups: IconCatalog.categoryGroups,
        selectedSymbolName: "cart.fill",
        onSelect: { _ in }
    )
    .preferredColorScheme(.dark)
}
