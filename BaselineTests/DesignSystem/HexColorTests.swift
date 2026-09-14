import XCTest
@testable import Baseline

/// Tests for the one piece of the design system that is pure logic.
///
/// These assert on `HexColor.components(_:)`, which returns numeric RGBA, and
/// never on `Color` values.  `Color` is an opaque, lazily resolved box whose
/// equality is not a reliable comparison of what you would see on screen, so a
/// test written against `Color` either passes for the wrong reason or fails for
/// one.  Splitting the parser out from the `Color` construction is what makes
/// this file possible, and that was the point of the split.
///
/// Every expected value below is hand-computed from the hex string, not
/// produced by running the parser.
final class HexColorTests: XCTestCase {

    private let fallback = HexColor.fallback

    // MARK: - Valid #RRGGBB

    func testParsesSixDigitHexWithHash() {
        // 0x0F = 15, 0x52 = 82, 0x57 = 87.  Alpha defaults to opaque.
        let parsed = HexColor.components("#0F5257")
        XCTAssertEqual(parsed, HexColor.RGBA(red: 15, green: 82, blue: 87, alpha: 255))
    }

    func testParsesBlackAndWhiteEndpoints() {
        XCTAssertEqual(HexColor.components("#000000"), HexColor.RGBA(red: 0, green: 0, blue: 0, alpha: 255))
        XCTAssertEqual(HexColor.components("#FFFFFF"), HexColor.RGBA(red: 255, green: 255, blue: 255, alpha: 255))
    }

    // MARK: - Valid #RRGGBBAA

    func testParsesEightDigitHexIncludingAlpha() {
        // 0xE8 = 232, 0xA3 = 163, 0x3D = 61, 0x80 = 128.
        let parsed = HexColor.components("#E8A33D80")
        XCTAssertEqual(parsed, HexColor.RGBA(red: 232, green: 163, blue: 61, alpha: 128))
    }

    func testParsesFullyTransparentEightDigitHex() {
        XCTAssertEqual(HexColor.components("#12345600"), HexColor.RGBA(red: 18, green: 52, blue: 86, alpha: 0))
    }

    // MARK: - Tolerated input shapes

    func testLowercaseInputParsesIdenticallyToUppercase() {
        XCTAssertEqual(HexColor.components("#0f5257"), HexColor.components("#0F5257"))
        XCTAssertEqual(HexColor.components("#e8a33d80"), HexColor.RGBA(red: 232, green: 163, blue: 61, alpha: 128))
    }

    func testMissingHashIsTolerated() {
        XCTAssertEqual(HexColor.components("0F5257"), HexColor.RGBA(red: 15, green: 82, blue: 87, alpha: 255))
        XCTAssertEqual(HexColor.components("0F525780"), HexColor.RGBA(red: 15, green: 82, blue: 87, alpha: 128))
    }

    func testSurroundingWhitespaceIsTolerated() {
        XCTAssertEqual(HexColor.components("  #0F5257  "), HexColor.RGBA(red: 15, green: 82, blue: 87, alpha: 255))
        XCTAssertEqual(HexColor.components("\n#0F5257\t"), HexColor.RGBA(red: 15, green: 82, blue: 87, alpha: 255))
    }

    func testInteriorWhitespaceIsRejected() {
        // Trimming is only allowed at the ends; "0F 52 57" is not a colour.
        XCTAssertNil(HexColor.components("#0F 52 57"))
    }

    // MARK: - Wrong length

    func testTooShortIsRejected() {
        XCTAssertNil(HexColor.components("#FFF"))
        XCTAssertNil(HexColor.components("#0F525"))
        XCTAssertNil(HexColor.components("#0"))
    }

    func testTooLongIsRejected() {
        XCTAssertNil(HexColor.components("#0F5257FF00"))
        XCTAssertNil(HexColor.components("#0F52577"))
    }

    // MARK: - Non-hex characters

    func testNonHexCharactersAreRejected() {
        XCTAssertNil(HexColor.components("#GGHHII"))
        XCTAssertNil(HexColor.components("#0F52Z7"))
        XCTAssertNil(HexColor.components("not a colour"))
    }

    func testSignedDigitGroupsAreRejected() {
        // Regression guard: Swift's UInt8("+1", radix: 16) returns 1, so a
        // parser that only checks length and then calls the integer
        // initialiser would accept these as valid colours.
        XCTAssertNil(HexColor.components("#+1+2+3"))
        XCTAssertNil(HexColor.components("#-1-2-3"))
    }

    func testHexPrefixNotationIsRejected() {
        XCTAssertNil(HexColor.components("0x0F5257"))
    }

    // MARK: - Empty input

    func testEmptyStringIsRejected() {
        XCTAssertNil(HexColor.components(""))
        XCTAssertNil(HexColor.components("#"))
    }

    func testWhitespaceOnlyStringIsRejected() {
        XCTAssertNil(HexColor.components("   "))
        XCTAssertNil(HexColor.components("\n\t "))
    }

    // MARK: - The documented fallback

    func testFallbackIsOpaqueMidGrey() {
        XCTAssertEqual(fallback, HexColor.RGBA(red: 128, green: 128, blue: 128, alpha: 255))
    }

    func testEveryInvalidInputResolvesToTheFallbackWithoutCrashing() {
        let garbage = [
            "",
            "#",
            "   ",
            "#FFF",
            "#0F525",
            "#0F5257FF00",
            "#GGHHII",
            "#+1+2+3",
            "0x0F5257",
            "not a colour",
            "#0F 52 57",
            "########",
            "😀😀😀"
        ]
        for input in garbage {
            XCTAssertEqual(
                HexColor.componentsOrFallback(input),
                fallback,
                "expected the fallback for \(input.debugDescription)"
            )
        }
    }

    func testValidInputIsUnaffectedByTheFallbackPath() {
        XCTAssertEqual(
            HexColor.componentsOrFallback("#0F5257"),
            HexColor.RGBA(red: 15, green: 82, blue: 87, alpha: 255)
        )
    }

    // MARK: - Every hue in BrandHues is parseable

    func testEveryBrandHueParses() {
        // If a pigment is ever mistyped, this is the test that catches it --
        // at build time on CI rather than as a grey rectangle on a device.
        let hues = [
            BrandHues.teal900, BrandHues.teal800, BrandHues.teal700,
            BrandHues.teal600, BrandHues.teal400, BrandHues.teal200,
            BrandHues.amber700, BrandHues.amber600, BrandHues.amber500,
            BrandHues.amber400, BrandHues.amber300,
            BrandHues.ink000, BrandHues.ink050, BrandHues.ink100,
            BrandHues.ink200, BrandHues.ink400, BrandHues.ink600,
            BrandHues.ink700, BrandHues.ink800, BrandHues.ink900,
            BrandHues.ink950, BrandHues.ink1000,
            BrandHues.positiveDark, BrandHues.positiveLight,
            BrandHues.negativeDark, BrandHues.negativeLight,
            BrandHues.cautionDark, BrandHues.cautionLight,
            BrandHues.scrimDark, BrandHues.scrimLight
        ]
        for hue in hues {
            XCTAssertNotNil(HexColor.components(hue), "unparseable pigment: \(hue)")
        }
    }
}
