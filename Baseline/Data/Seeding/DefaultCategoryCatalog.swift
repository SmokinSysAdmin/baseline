import Foundation

/// One row in the first-run category list, as plain values.
///
/// A value type rather than a `CategoryRecord` so the catalogue is inert data
/// that can be read and asserted on without a `ModelContext` — the seeder is the
/// only thing that turns it into records.
struct SeededCategory: Equatable, Sendable {
    let name: String
    let symbolName: String
    let colorHex: String
    let kind: CategoryKind
    let isSystem: Bool
    let sortIndex: Int
}

/// The categories a brand-new install starts with.
///
/// ## Why seed at all
/// An empty category list makes the very first transaction the hardest one to
/// enter: before recording a coffee the user has to invent a taxonomy, name it,
/// pick a glyph and pick a colour. Seeding a usable set means the first
/// transaction takes one tap, and the user edits, archives or renames from a
/// working starting point instead of a blank page.
///
/// ## Why this particular list
/// Seventeen user-facing rows: fourteen expense and three income. Enough to
/// classify ordinary spending without a "more" button, few enough that the picker
/// is one short scroll. Every name is a plain English noun phrase describing what
/// the money was for, not a finance term, because the label has to be readable at
/// a glance in a dense list.
///
/// ## Symbols
/// Every `symbolName` is drawn from the app's own icon allowlist (see
/// `IconCatalog`) and is a long-standing SF Symbol that has shipped since well
/// before iOS 18 — no variants added in a recent release, and no symbol that
/// requires a specific weight or a multicolour rendering mode to be legible. A
/// seeded category whose glyph fails to resolve renders as a blank square on the
/// first screen the user ever sees, so the conservative choice is the only
/// acceptable one. Because they come from the allowlist, a user editing a seeded
/// category also finds its current glyph already selected in the picker.
///
/// ## Colours
/// One authored ramp of fourteen hues plus three for income, all held at a
/// similar mid saturation and mid lightness so no row shouts louder than its
/// neighbours and every one of them clears a legible contrast ratio against both
/// the light and the dark surface. Hues are spaced around the wheel rather than
/// clustered, because the colour is a *recognition* cue in a list and two
/// near-identical teals defeat the purpose. The system row is the one deliberate
/// exception: a desaturated slate, so "Uncategorized" reads as an absence of a
/// choice rather than as another category.
enum DefaultCategoryCatalog {

    /// The single `isSystem` fallback category.
    ///
    /// ## Why it exists as a real row
    /// `CategoryService.delete(_:reassigningTo:)` needs somewhere to move
    /// transactions when the user deletes a category without nominating a
    /// destination. Leaving them with `category == nil` would work for display —
    /// `CategoryMapper` renders `nil` under this same name — but a `nil` category
    /// cannot be budgeted against, cannot be filtered to, and gives the user no
    /// way to find that money later. A real row can do all three.
    ///
    /// It is `.both` so it can hold income as well as expense, it sorts last, and
    /// `CategoryService` refuses to delete it. Its name comes from
    /// `CategoryMapper` so that the row and the `nil` fallback can never drift
    /// apart and show the user two different labels for the same thing.
    static let uncategorized = SeededCategory(
        name: CategoryMapper.uncategorizedName,
        symbolName: CategoryMapper.uncategorizedSymbolName,
        colorHex: CategoryMapper.uncategorizedColorHex,
        kind: .both,
        isSystem: true,
        sortIndex: 900
    )

    /// The fourteen seeded expense categories, in picker order.
    ///
    /// Ordered by how often an ordinary week touches them, not alphabetically:
    /// groceries and eating out are at the top because they are what the user is
    /// most often about to tap.
    static let expense: [SeededCategory] = [
        SeededCategory(name: "Groceries", symbolName: "cart.fill", colorHex: "#1F6F78", kind: .expense, sortIndex: 0),
        SeededCategory(name: "Eating Out", symbolName: "fork.knife", colorHex: "#2A8B7A", kind: .expense, sortIndex: 1),
        SeededCategory(name: "Coffee & Snacks", symbolName: "cup.and.saucer.fill", colorHex: "#C08A2E", kind: .expense, sortIndex: 2),
        SeededCategory(name: "Getting Around", symbolName: "bus", colorHex: "#3C6296", kind: .expense, sortIndex: 3),
        SeededCategory(name: "Fuel & Parking", symbolName: "fuelpump.fill", colorHex: "#7A4A86", kind: .expense, sortIndex: 4),
        SeededCategory(name: "Rent & Home", symbolName: "house.fill", colorHex: "#2E7391", kind: .expense, sortIndex: 5),
        SeededCategory(name: "Power & Water", symbolName: "lightbulb.fill", colorHex: "#A08A33", kind: .expense, sortIndex: 6),
        SeededCategory(name: "Phone & Internet", symbolName: "wifi", colorHex: "#56508F", kind: .expense, sortIndex: 7),
        SeededCategory(name: "Health & Pharmacy", symbolName: "cross.case.fill", colorHex: "#B14A55", kind: .expense, sortIndex: 8),
        SeededCategory(name: "Sport & Fitness", symbolName: "figure.walk", colorHex: "#3E8F4E", kind: .expense, sortIndex: 9),
        SeededCategory(name: "Going Out", symbolName: "film.fill", colorHex: "#9C4470", kind: .expense, sortIndex: 10),
        SeededCategory(name: "Clothes", symbolName: "tshirt.fill", colorHex: "#C4722F", kind: .expense, sortIndex: 11),
        SeededCategory(name: "Pets", symbolName: "pawprint.fill", colorHex: "#6E9440", kind: .expense, sortIndex: 12),
        SeededCategory(name: "Subscriptions", symbolName: "doc.text.fill", colorHex: "#BB5A3C", kind: .expense, sortIndex: 13)
    ]

    /// The three seeded income categories, in picker order.
    ///
    /// Three is enough: most people have one regular income, occasionally a
    /// second, and everything else is a one-off. A longer income list would be
    /// mostly empty rows in every breakdown.
    static let income: [SeededCategory] = [
        SeededCategory(name: "Pay", symbolName: "briefcase.fill", colorHex: "#2F7D5B", kind: .income, sortIndex: 20),
        SeededCategory(name: "Side Work", symbolName: "dollarsign.circle.fill", colorHex: "#157F86", kind: .income, sortIndex: 21),
        SeededCategory(name: "Gifts & Refunds", symbolName: "gift.fill", colorHex: "#D1A03A", kind: .income, sortIndex: 22)
    ]

    /// Everything the seeder inserts, in insertion order: expenses, then income,
    /// then the system fallback last so its high `sortIndex` matches its position.
    static let all: [SeededCategory] = expense + income + [uncategorized]
}

extension SeededCategory {
    /// Convenience initializer for the catalogue's own literals, where `isSystem`
    /// is almost always `false`.
    ///
    /// The default is on this initializer rather than on the stored property so
    /// that the one `isSystem: true` row has to say so explicitly and is
    /// impossible to miss when reading the list.
    init(name: String, symbolName: String, colorHex: String, kind: CategoryKind, sortIndex: Int) {
        self.init(
            name: name,
            symbolName: symbolName,
            colorHex: colorHex,
            kind: kind,
            isSystem: false,
            sortIndex: sortIndex
        )
    }
}
