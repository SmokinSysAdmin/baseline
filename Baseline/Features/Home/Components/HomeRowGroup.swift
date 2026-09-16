import SwiftUI

/// A card holding a short stack of rows, separated by hairlines.
///
/// Shared by the home screen's "Coming up" and "Recent" sections so the two read as the
/// same kind of object — a small excerpt of a longer list — rather than as two lists
/// that happen to sit on the same screen.
///
/// ## Why this takes a collection instead of a `@ViewBuilder` block
/// The obvious spelling is `HomeRowGroup { ForEach(…) { row } }`, and it cannot draw the
/// separators: a result builder hands this view one opaque `Content`, and there is no
/// way to reach between its children to interleave anything. Taking the items and a row
/// closure means the divider logic lives in exactly one place and the *last* row can be
/// guaranteed not to have one — a trailing hairline against the card's bottom padding is
/// the small, persistent wrongness this shape exists to rule out.
///
/// ## Why a card and not a `List`
/// The home screen is a `ScrollView` of cards. A `List` inside a `ScrollView` has an
/// undefined height and either collapses or scrolls independently, and both look like
/// bugs. Rows in a `VStack` inside a `SurfaceCard` are laid out by their own content.
struct HomeRowGroup<Item: Identifiable, RowContent: View>: View {

    private let items: [Item]
    private let row: (Item) -> RowContent

    init(items: [Item], @ViewBuilder row: @escaping (Item) -> RowContent) {
        self.items = items
        self.row = row
    }

    var body: some View {
        SurfaceCard(padding: Spacing.m) {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    row(item)

                    // Compared by id rather than by index: `ForEach` gives no index
                    // here, and enumerating would key the rows on position, which is
                    // the one thing that changes when an entry is added or posted.
                    if item.id != items.last?.id {
                        Divider().overlay(Palette.hairline)
                    }
                }
            }
        }
    }
}

#Preview {
    HomeRowGroup(
        items: [
            TransactionSnapshot(
                amount: Money(minorUnits: 4_285),
                kind: .expense,
                date: Date(),
                payee: "Corner Market",
                accountName: "Everyday",
                categoryName: "Groceries",
                categorySymbolName: "cart.fill",
                categoryColorHex: "#166E74"
            ),
            TransactionSnapshot(
                amount: Money(minorUnits: 412_000),
                kind: .income,
                date: Date(),
                payee: "Monthly pay",
                accountName: "Everyday",
                categoryName: "Salary",
                categorySymbolName: "briefcase.fill"
            )
        ]
    ) { snapshot in
        TransactionRow(snapshot: snapshot, balancesHidden: false)
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
