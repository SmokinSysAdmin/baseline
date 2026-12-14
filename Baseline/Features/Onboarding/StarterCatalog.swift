import Foundation

/// The categories and first account a new household is offered during setup.
///
/// The same list the server used to create on its own. It lives in the app now
/// because the person setting up the household chooses from it; the server
/// only creates "Uncategorized", which every household must have.
enum StarterCatalog {

    static let expenseCategories: [CategoryDraft] = [
        CategoryDraft(name: "Groceries", kind: .expense, symbolName: "cart.fill", colorHex: "#1F6F78", sortIndex: 0),
        CategoryDraft(name: "Eating Out", kind: .expense, symbolName: "fork.knife", colorHex: "#2A8B7A", sortIndex: 1),
        CategoryDraft(name: "Coffee & Snacks", kind: .expense, symbolName: "cup.and.saucer.fill", colorHex: "#C08A2E", sortIndex: 2),
        CategoryDraft(name: "Getting Around", kind: .expense, symbolName: "bus", colorHex: "#3C6296", sortIndex: 3),
        CategoryDraft(name: "Fuel & Parking", kind: .expense, symbolName: "fuelpump.fill", colorHex: "#7A4A86", sortIndex: 4),
        CategoryDraft(name: "Rent & Home", kind: .expense, symbolName: "house.fill", colorHex: "#2E7391", sortIndex: 5),
        CategoryDraft(name: "Power & Water", kind: .expense, symbolName: "lightbulb.fill", colorHex: "#A08A33", sortIndex: 6),
        CategoryDraft(name: "Phone & Internet", kind: .expense, symbolName: "wifi", colorHex: "#56508F", sortIndex: 7),
        CategoryDraft(name: "Health & Pharmacy", kind: .expense, symbolName: "cross.case.fill", colorHex: "#B14A55", sortIndex: 8),
        CategoryDraft(name: "Sport & Fitness", kind: .expense, symbolName: "figure.walk", colorHex: "#3E8F4E", sortIndex: 9),
        CategoryDraft(name: "Going Out", kind: .expense, symbolName: "film.fill", colorHex: "#9C4470", sortIndex: 10),
        CategoryDraft(name: "Clothes", kind: .expense, symbolName: "tshirt.fill", colorHex: "#C4722F", sortIndex: 11),
        CategoryDraft(name: "Pets", kind: .expense, symbolName: "pawprint.fill", colorHex: "#6E9440", sortIndex: 12),
        CategoryDraft(name: "Subscriptions", kind: .expense, symbolName: "doc.text.fill", colorHex: "#BB5A3C", sortIndex: 13),
    ]

    static let incomeCategories: [CategoryDraft] = [
        CategoryDraft(name: "Pay", kind: .income, symbolName: "briefcase.fill", colorHex: "#2F7D5B", sortIndex: 20),
        CategoryDraft(name: "Side Work", kind: .income, symbolName: "dollarsign.circle.fill", colorHex: "#157F86", sortIndex: 21),
        CategoryDraft(name: "Gifts & Refunds", kind: .income, symbolName: "gift.fill", colorHex: "#D1A03A", sortIndex: 22),
    ]

    static let allCategories = expenseCategories + incomeCategories

    /// The one account every new household is offered, in `currency`.
    static func firstAccount(currency: String) -> AccountDraft {
        AccountDraft(name: "Cash", kind: .cash, currencyCode: currency, symbolName: "banknote.fill", colorHex: "#0F5257")
    }

    /// The phone's own currency, or US dollars when the region has none.
    static var regionCurrency: String {
        let code = Locale.current.currency?.identifier ?? "USD"
        return ValidationRules.isValidCurrencyCode(code) ? code : "USD"
    }
}
