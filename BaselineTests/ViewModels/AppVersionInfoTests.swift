import XCTest
@testable import Baseline

/// Tests for ``AppVersionInfo``.
///
/// The type exists to be testable *without a bundle*: `Bundle.main.infoDictionary`
/// is empty in a unit-test host in several perfectly ordinary configurations, and a
/// version label derived directly from it would therefore be untestable exactly
/// where it matters. Every case below hands in a plain dictionary instead.
///
/// The bug being guarded is small and embarrassing rather than dangerous: an About
/// screen whose version row reads `" ()"`, or is blank, or — in the version of this
/// code that reaches for `!` — kills the app on a build where the key is absent.
final class AppVersionInfoTests: XCTestCase {

    // MARK: - Helpers

    private func makeSubject(short: String? = nil, build: String? = nil) -> AppVersionInfo {
        var dictionary: [String: Any] = [:]
        if let short {
            dictionary[AppVersionInfo.shortVersionKey] = short
        }
        if let build {
            dictionary[AppVersionInfo.buildKey] = build
        }
        return AppVersionInfo(infoDictionary: dictionary)
    }

    // MARK: - The ordinary case

    /// What a real build produces: `MARKETING_VERSION` 1.0 and
    /// `CURRENT_PROJECT_VERSION` 1, as set in `Baseline.xcodeproj`.
    func testShortVersionAndBuildRenderAsVersionThenBuildInBrackets() {
        let info = makeSubject(short: "1.0", build: "1")

        XCTAssertEqual(info.displayText, "1.0 (1)")
    }

    // MARK: - Degradation

    /// The whole reason this type takes a dictionary rather than reading the bundle:
    /// a missing key has to degrade to something a person can read, in a screen that
    /// is still worth showing.
    func testBothKeysMissingYieldsAReadableFallbackRatherThanAnEmptyLabel() {
        let info = makeSubject()

        XCTAssertFalse(
            info.displayText.isEmpty,
            "an empty version row looks like a rendering bug; the fallback has to say something"
        )
        XCTAssertEqual(info.displayText, AppVersionInfo.unknownText)
    }

    /// The `" ()"` bug: interpolating an absent build number into the brackets
    /// anyway produces `1.0 ()`, which reads as a truncated string rather than as a
    /// missing value.
    func testMissingBuildNumberYieldsTheShortVersionAloneWithNoEmptyBrackets() {
        let info = makeSubject(short: "1.0")

        XCTAssertEqual(info.displayText, "1.0")
        XCTAssertFalse(
            info.displayText.contains("("),
            "no build number means no brackets at all, not empty ones"
        )
    }

    /// The mirror image, which a CI build genuinely can produce: an agent that
    /// stamps `CURRENT_PROJECT_VERSION` but leaves `MARKETING_VERSION` unset.
    func testMissingShortVersionStillNamesTheBuild() {
        let info = makeSubject(build: "42")

        XCTAssertEqual(info.displayText, "Build 42")
    }

    // MARK: - Hostile input

    /// A key that is present but blank is the same thing as an absent key, and has
    /// to be treated that way — otherwise the row renders `" ( )"`.
    func testWhitespaceOnlyValuesAreTreatedAsAbsent() {
        let info = makeSubject(short: "   ", build: "\n")

        XCTAssertNil(info.shortVersion)
        XCTAssertNil(info.build)
        XCTAssertEqual(info.displayText, AppVersionInfo.unknownText)
    }

    /// `infoDictionary` is `[String: Any]?`, so the values genuinely can be
    /// non-strings. Reading one as a `String` must miss rather than trap.
    func testNonStringValuesAreTreatedAsAbsentRatherThanTrapping() {
        let info = AppVersionInfo(infoDictionary: [
            AppVersionInfo.shortVersionKey: 1.0,
            AppVersionInfo.buildKey: 7
        ])

        XCTAssertEqual(
            info.displayText, AppVersionInfo.unknownText,
            "a forced cast here would crash the About screen on a malformed plist"
        )
    }

    /// The nil dictionary, which is what `Bundle.main.infoDictionary` answers when
    /// there is no readable plist at all.
    func testNilDictionaryIsHandled() {
        let info = AppVersionInfo(infoDictionary: nil)

        XCTAssertEqual(info.displayText, AppVersionInfo.unknownText)
    }
}
