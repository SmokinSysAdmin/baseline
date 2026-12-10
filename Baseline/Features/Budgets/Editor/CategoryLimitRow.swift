import SwiftUI

/// One row in the budget editor's limit list: the category, plus the labels needed
/// to draw it even if that category has since been archived or hard-deleted.
///
/// Declared beside the row that renders it rather than on the view model, so the
/// editor's state type stays about state.
struct BudgetLimitEditorRow: Identifiable, Equatable {

    /// The category this limit applies to. Unique within a budget, because
    /// `BudgetService.setLimit` upserts rather than adding a second row for a
    /// category that already has one — which is what makes it usable as identity.
    let categoryID: UUID

    let categoryName: String
    let symbolName: String
    let colorHex: String

    var id: UUID { categoryID }

    /// Labels one limit from the freshest data available.
    ///
    /// Live category data wins, because a category renamed since the editor opened
    /// should show its new name. When the category is not in `categories` — archived,
    /// so the picker no longer offers it, or hard-deleted — the denormalized labels
    /// the budget's own limit carries are used instead, which is exactly why
    /// `BudgetLimitSnapshot` keeps them. Falling through to a generic name is the last
    /// resort, so a row can never render blank.
    static func resolve(
        categoryID: UUID,
        categories: [CategorySnapshot],
        seededLimits: [BudgetLimitSnapshot]
    ) -> BudgetLimitEditorRow {
        if let category = categories.first(where: { $0.id == categoryID }) {
            return BudgetLimitEditorRow(
                categoryID: categoryID,
                categoryName: category.name,
                symbolName: category.symbolName,
                colorHex: category.colorHex
            )
        }
        let seeded = seededLimits.first { $0.categoryID == categoryID }
        return BudgetLimitEditorRow(
            categoryID: categoryID,
            categoryName: seeded?.categoryName ?? "Category",
            symbolName: seeded?.categorySymbolName ?? "",
            colorHex: seeded?.categoryColorHex ?? ""
        )
    }
}

/// One category's limit inside the budget editor: the category, an amount field,
/// and a way to take the limit off again.
///
/// ## How the field reads what is typed
/// See ``MoneyFieldText``: `250` is 250.00, and `12.50` is 12.50.
///
/// The currency *symbol* is drawn beside the field rather than inside the editable
/// text, because a symbol inside the field would be something the user can
/// backspace into.
///
/// ## Why removal is a button and not a swipe
/// This row is inside a scrolling form, not a `List`, so there is no swipe
/// container to hang an action on — and a limit is removed often enough while
/// setting a budget up that hiding the action behind a gesture would be worse
/// anyway.
struct CategoryLimitRow: View {

    private let categoryName: String
    private let symbolName: String
    private let tint: Color
    private let currencySymbol: String
    @Binding private var amountText: String
    private let onRemove: () -> Void

    /// - Parameters:
    ///   - categoryName: The category this limit applies to.
    ///   - symbolName: Its glyph, resolved through `IconCatalog` by `SymbolBadge`.
    ///   - tint: Its colour, already resolved by `LedgerStyle.tint(forHex:)`.
    ///   - currencySymbol: A short currency marker shown beside the field — the
    ///     ISO code is fine; this row does not attempt to localise a symbol.
    ///   - amountText: The limit as typed. The owner sanitises it on write; see
    ///     ``MoneyFieldText``.
    ///   - onRemove: Takes the limit off this category.
    init(
        categoryName: String,
        symbolName: String,
        tint: Color,
        currencySymbol: String,
        amountText: Binding<String>,
        onRemove: @escaping () -> Void
    ) {
        self.categoryName = categoryName
        self.symbolName = symbolName
        self.tint = tint
        self.currencySymbol = currencySymbol
        self._amountText = amountText
        self.onRemove = onRemove
    }

    var body: some View {
        HStack(spacing: Spacing.m) {
            SymbolBadge(symbolName: symbolName, tint: tint)

            Text(categoryName)
                .font(Typography.titleM)
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)

            Spacer(minLength: Spacing.s)

            amountField

            Button {
                onRemove()
            } label: {
                Image(systemName: IconCatalog.resolved("xmark"))
                    .font(Typography.caption)
            }
            .buttonStyle(QuietButtonStyle(prominence: .inline, destructive: true))
            .accessibilityLabel("Remove the limit on \(categoryName)")
        }
        .frame(minHeight: Spacing.rowMinHeight)
    }

    private var amountField: some View {
        AmountField(
            text: $amountText,
            currencyCode: currencySymbol,
            accessibilityLabel: "Monthly limit for \(categoryName)"
        )
        .frame(width: 140)
    }
}

#Preview {
    VStack(spacing: Spacing.m) {
        CategoryLimitRow(
            categoryName: "Groceries",
            symbolName: "cart.fill",
            tint: LedgerStyle.tint(forHex: "#166E74"),
            currencySymbol: "USD",
            amountText: .constant("250.00"),
            onRemove: { }
        )

        CategoryLimitRow(
            categoryName: "Transport",
            symbolName: "bus",
            tint: LedgerStyle.tint(forHex: ""),
            currencySymbol: "USD",
            amountText: .constant(""),
            onRemove: { }
        )
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
