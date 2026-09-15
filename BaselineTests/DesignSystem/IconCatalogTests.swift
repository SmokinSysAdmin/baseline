import XCTest
@testable import Baseline

/// Tests for the icon allowlist.
///
/// `IconCatalog.resolved(_:)` is a gate: a name it does not recognise comes back
/// as a question mark.  That makes the membership set itself the thing worth
/// testing -- a symbol that is offered in a picker, or stored as a model
/// default, but left out of the flattened set silently degrades every row that
/// uses it, with no build error and no crash to notice it by.
final class IconCatalogTests: XCTestCase {

    /// The default `symbolName` on `AccountRecord` and on the seeded account.
    /// Duplicated here as a literal on purpose: if the model default ever moves,
    /// this test should fail rather than follow it.
    private let accountDefaultSymbol = "banknote.fill"

    // MARK: - The account default

    func testAccountDefaultSymbolResolvesToItself() {
        // Regression guard for the bug this group was added to fix: the account
        // default was absent from the allowlist, so every account -- seeded or
        // hand-created -- rendered as the fallback.
        XCTAssertEqual(IconCatalog.resolved(accountDefaultSymbol), accountDefaultSymbol)
        XCTAssertNotEqual(IconCatalog.resolved(accountDefaultSymbol), IconCatalog.fallbackSymbolName)
    }

    func testAccountDefaultSymbolIsKnown() {
        XCTAssertTrue(IconCatalog.isKnown(accountDefaultSymbol))
        XCTAssertTrue(IconCatalog.knownSymbolNames.contains(accountDefaultSymbol))
    }

    func testAccountDefaultSymbolIsOfferedInAnAccountGroup() {
        // Being resolvable is not enough; a picker has to be able to show it.
        let offered = IconCatalog.allAccountIcons.map { $0.symbolName }
        XCTAssertTrue(offered.contains(accountDefaultSymbol))
    }

    // MARK: - Category symbols still resolve

    func testKnownCategorySymbolsResolveToThemselves() {
        for symbol in ["fork.knife", "car.fill", "house.fill", "tag.fill"] {
            XCTAssertEqual(IconCatalog.resolved(symbol), symbol)
        }
    }

    func testEveryOfferedIconResolvesToItself() {
        // The flattening in `knownSymbolNames` is the part that broke once.
        // This asserts that nothing a picker can offer falls through the gate.
        for icon in IconCatalog.allCategoryIcons + IconCatalog.allAccountIcons {
            XCTAssertEqual(
                IconCatalog.resolved(icon.symbolName),
                icon.symbolName,
                "offered but unresolvable: \(icon.symbolName)"
            )
        }
    }

    func testEveryUtilitySymbolResolvesToItself() {
        for symbol in IconCatalog.utilitySymbolNames {
            XCTAssertEqual(IconCatalog.resolved(symbol), symbol)
        }
    }

    // MARK: - Unknown names still fall back

    func testUnknownSymbolsFallBack() {
        let unknown = [
            "definitely.not.a.symbol",
            "banknote.fill.fill",
            "Banknote.fill",
            "",
            "   ",
            "😀"
        ]
        for symbol in unknown {
            XCTAssertEqual(
                IconCatalog.resolved(symbol),
                IconCatalog.fallbackSymbolName,
                "expected the fallback for \(symbol.debugDescription)"
            )
            XCTAssertFalse(IconCatalog.isKnown(symbol))
        }
    }

    func testFallbackSymbolIsItselfKnown() {
        // Otherwise resolving the fallback would be a pointless round trip that
        // still looks broken to anyone reading the allowlist.
        XCTAssertTrue(IconCatalog.isKnown(IconCatalog.fallbackSymbolName))
        XCTAssertEqual(
            IconCatalog.resolved(IconCatalog.fallbackSymbolName),
            IconCatalog.fallbackSymbolName
        )
    }

    // MARK: - Group shape

    func testAccountGroupsAreNonEmptyAndTitled() {
        XCTAssertFalse(IconCatalog.accountGroups.isEmpty)
        for group in IconCatalog.accountGroups {
            XCTAssertFalse(group.title.isEmpty)
            XCTAssertFalse(group.icons.isEmpty, "empty account group: \(group.title)")
        }
    }

    func testAccountGroupsAreSeparateFromCategoryGroups() {
        // An account picker should not be offered `fork.knife`.
        let accountTitles = Set(IconCatalog.accountGroups.map { $0.title })
        let categoryTitles = Set(IconCatalog.categoryGroups.map { $0.title })
        XCTAssertTrue(accountTitles.isDisjoint(with: categoryTitles))
        XCTAssertFalse(IconCatalog.allAccountIcons.contains { $0.symbolName == "fork.knife" })
    }

    func testNoDuplicateSymbolsWithinAGroup() {
        for group in IconCatalog.categoryGroups + IconCatalog.accountGroups {
            let names = group.icons.map { $0.symbolName }
            XCTAssertEqual(
                names.count,
                Set(names).count,
                "duplicate symbol inside group: \(group.title)"
            )
        }
    }

    func testEveryIconHasADisplayName() {
        for icon in IconCatalog.allCategoryIcons + IconCatalog.allAccountIcons {
            XCTAssertFalse(icon.displayName.isEmpty, "unnamed icon: \(icon.symbolName)")
            XCTAssertNotNil(IconCatalog.displayName(for: icon.symbolName))
        }
    }

    func testDisplayNameIsNilForUnknownSymbols() {
        XCTAssertNil(IconCatalog.displayName(for: "definitely.not.a.symbol"))
    }
}
