import Foundation

/// One entry in the icon allowlist.
struct IconOption: Identifiable, Hashable {
    /// An SF Symbol name.
    let symbolName: String
    /// What the user sees in a picker.
    let displayName: String

    var id: String { symbolName }

    init(_ symbolName: String, _ displayName: String) {
        self.symbolName = symbolName
        self.displayName = displayName
    }
}

/// A titled run of icons, for a sectioned picker.
///
/// Named `IconGroup` rather than `IconSection` because `Section` is a banned
/// type name in this project -- it collides with `SwiftUI.Section`.
struct IconGroup: Identifiable, Hashable {
    let title: String
    let icons: [IconOption]

    var id: String { title }
}

/// A **closed allowlist** of SF Symbols.
///
/// This exists because an invalid symbol name is not a build error.  `Image(systemName:)`
/// with a typo, or with a symbol that only exists on a newer OS, renders as an
/// empty rectangle at runtime with no diagnostic at all -- and this project is
/// authored without a simulator to notice that in.  A closed list, referenced
/// through ``resolved(_:)``, is the only real defence.
///
/// Every name below shipped in iOS 13-16 and is therefore safe on the iOS 18
/// deployment target.  Nothing recent, nothing clever, no variants that were
/// renamed between releases.
enum IconCatalog {

    /// The symbol used whenever an unknown name reaches the UI.  A visible
    /// question mark beats an invisible blank.
    static let fallbackSymbolName = "questionmark.circle"

    // MARK: - Category groups (what a picker shows)

    static let categoryGroups: [IconGroup] = [
        IconGroup(title: "Food & drink", icons: [
            IconOption("fork.knife", "Restaurant"),
            IconOption("cart.fill", "Groceries"),
            IconOption("cup.and.saucer.fill", "Coffee"),
            IconOption("takeoutbag.and.cup.and.straw.fill", "Takeout"),
            IconOption("wineglass.fill", "Drinks")
        ]),
        IconGroup(title: "Transport", icons: [
            IconOption("car.fill", "Car"),
            IconOption("fuelpump.fill", "Fuel"),
            IconOption("bus", "Transit"),
            IconOption("airplane", "Flights"),
            IconOption("bicycle", "Cycling")
        ]),
        IconGroup(title: "Home", icons: [
            IconOption("house.fill", "Housing"),
            IconOption("bed.double.fill", "Furnishing"),
            IconOption("lightbulb.fill", "Electricity"),
            IconOption("drop.fill", "Water"),
            IconOption("flame.fill", "Heating"),
            IconOption("wrench.and.screwdriver.fill", "Repairs")
        ]),
        IconGroup(title: "Health", icons: [
            IconOption("heart.fill", "Health"),
            IconOption("cross.case.fill", "Medical"),
            IconOption("pills.fill", "Pharmacy"),
            IconOption("figure.walk", "Fitness"),
            IconOption("stethoscope", "Clinic")
        ]),
        IconGroup(title: "Entertainment", icons: [
            IconOption("gamecontroller.fill", "Games"),
            IconOption("film.fill", "Movies"),
            IconOption("music.note", "Music"),
            IconOption("book.fill", "Books"),
            IconOption("theatermasks.fill", "Events")
        ]),
        IconGroup(title: "Bills", icons: [
            IconOption("doc.text.fill", "Bills"),
            IconOption("creditcard.fill", "Card payment"),
            IconOption("wifi", "Internet"),
            IconOption("phone.fill", "Phone"),
            IconOption("umbrella.fill", "Insurance")
        ]),
        IconGroup(title: "Income", icons: [
            IconOption("briefcase.fill", "Salary"),
            IconOption("dollarsign.circle.fill", "Payment"),
            IconOption("chart.bar.fill", "Investments"),
            IconOption("gift.fill", "Gift"),
            IconOption("arrow.down.circle.fill", "Deposit")
        ]),
        IconGroup(title: "Savings", icons: [
            IconOption("building.columns.fill", "Bank"),
            IconOption("lock.fill", "Locked away"),
            IconOption("target", "Goal"),
            IconOption("leaf.fill", "Long term"),
            IconOption("sparkles", "Windfall")
        ]),
        IconGroup(title: "Everything else", icons: [
            IconOption("tag.fill", "General"),
            IconOption("graduationcap.fill", "Education"),
            IconOption("tshirt.fill", "Clothing"),
            IconOption("pawprint.fill", "Pets"),
            IconOption("scissors", "Personal care"),
            IconOption("ellipsis.circle.fill", "Other")
        ])
    ]

    // MARK: - Account groups (what an account picker shows)

    /// Icons for accounts and payment methods, kept apart from
    /// ``categoryGroups`` so that an account picker offers wallets and banks
    /// rather than groceries and pets.
    ///
    /// `banknote.fill` leads the list deliberately: it is the default
    /// `symbolName` on every new account record, so if it were missing here
    /// the seeded account would render as a question mark.
    static let accountGroups: [IconGroup] = [
        IconGroup(title: "Cash & cards", icons: [
            IconOption("banknote.fill", "Cash"),
            IconOption("creditcard.fill", "Credit card"),
            IconOption("wallet.pass.fill", "Wallet"),
            IconOption("giftcard.fill", "Gift card")
        ]),
        IconGroup(title: "Banking", icons: [
            IconOption("building.columns.fill", "Bank account"),
            IconOption("lock.fill", "Savings vault"),
            IconOption("chart.line.uptrend.xyaxis", "Investments"),
            IconOption("case.fill", "Business")
        ]),
        IconGroup(title: "Currencies", icons: [
            IconOption("dollarsign.circle.fill", "Dollar"),
            IconOption("eurosign.circle.fill", "Euro"),
            IconOption("sterlingsign.circle.fill", "Pound"),
            IconOption("bag.fill", "Store credit")
        ])
    ]

    /// Symbols the app chrome uses.  Not offered in pickers, but still valid
    /// input to ``resolved(_:)`` so that toolbars and empty states are not
    /// rewritten as question marks.
    static let utilitySymbolNames: [String] = [
        "plus",
        "minus",
        "chevron.right",
        "chevron.down",
        "xmark",
        "checkmark",
        "delete.left",
        "gearshape.fill",
        "eye.fill",
        "eye.slash.fill",
        "exclamationmark.triangle.fill",
        "info.circle.fill",
        "arrow.up.right",
        "arrow.right",
        "arrow.down.left",
        "arrow.triangle.2.circlepath",
        "tray",
        "magnifyingglass",
        "calendar",
        "questionmark.circle",
        "person.badge.plus",
        "person.2.fill",
        "rectangle.portrait.and.arrow.right",
        "envelope.fill"
    ]

    // MARK: - Lookup

    /// Every category icon, flattened, in group order.
    static let allCategoryIcons: [IconOption] = categoryGroups.flatMap { $0.icons }

    /// Every account icon, flattened, in group order.
    static let allAccountIcons: [IconOption] = accountGroups.flatMap { $0.icons }

    /// Every name this catalog vouches for.
    static let knownSymbolNames: Set<String> = {
        var names = Set(allCategoryIcons.map { $0.symbolName })
        names.formUnion(allAccountIcons.map { $0.symbolName })
        names.formUnion(utilitySymbolNames)
        return names
    }()

    /// True when `symbolName` is on the allowlist.
    static func isKnown(_ symbolName: String) -> Bool {
        knownSymbolNames.contains(symbolName)
    }

    /// The gate every component should pass a symbol name through: returns the
    /// name if it is vouched for, ``fallbackSymbolName`` otherwise.
    static func resolved(_ symbolName: String) -> String {
        isKnown(symbolName) ? symbolName : fallbackSymbolName
    }

    /// The display name for a known symbol, or `nil`.
    ///
    /// Category icons win where a symbol appears in both lists, so an existing
    /// caller asking about a category symbol keeps the answer it always got.
    static func displayName(for symbolName: String) -> String? {
        if let category = allCategoryIcons.first(where: { $0.symbolName == symbolName }) {
            return category.displayName
        }
        return allAccountIcons.first { $0.symbolName == symbolName }?.displayName
    }
}
