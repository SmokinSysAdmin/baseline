import Foundation

/// The app's version and build number, ready to render in one label.
///
/// ## Why this takes a dictionary instead of reading `Bundle.main`
///
/// Because a type that reaches for `Bundle.main.infoDictionary` internally cannot
/// be tested. Under a unit-test host `Bundle.main` is the *test runner's* bundle in
/// several perfectly ordinary configurations, so `CFBundleShortVersionString` is
/// either absent or belongs to something else entirely — which means the one case
/// worth pinning (a missing key) is also the case the test cannot construct on
/// purpose. Taking `[String: Any]?` moves the bundle lookup to the single call site
/// that genuinely needs it (``AboutVersionRow``) and leaves everything interesting
/// here as a pure function of its input.
///
/// ## Where the values come from
///
/// `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `Baseline.xcodeproj`. This
/// project has no `Info.plist` file — it is `INFOPLIST_KEY_*` only — so the two
/// keys below are *generated* at build time from those settings rather than
/// checked in. That is also why the missing-key path is not hypothetical: a
/// mis-set build setting produces a dictionary without them and no build error.
///
/// ## Why nothing here traps
///
/// The obvious spelling of ``displayText`` is
/// `"\(dict["CFBundleShortVersionString"] as! String) (\(…))"`, and every part of
/// that line is a crash waiting for a malformed plist — in an About screen, where
/// nothing the user did was wrong. Every read degrades instead: a missing key, a
/// blank string and a non-`String` value all mean "absent", and absent has a
/// readable rendering.
struct AppVersionInfo: Equatable {

    /// The user-facing version, e.g. `1.0`. Generated from `MARKETING_VERSION`.
    static let shortVersionKey = "CFBundleShortVersionString"

    /// The build, e.g. `1`. Generated from `CURRENT_PROJECT_VERSION`.
    static let buildKey = "CFBundleVersion"

    /// Shown when neither key is readable.
    ///
    /// A word rather than an em-dash or an empty string: a blank version row reads
    /// as a rendering bug, and a dash reads as "zero". "Unknown" is the honest
    /// answer and is the only one a user could sensibly quote in a bug report.
    static let unknownText = "Unknown"

    /// The marketing version, or `nil` when it is absent, blank or not a string.
    let shortVersion: String?

    /// The build number, under the same rules.
    let build: String?

    /// - Parameter infoDictionary: Typically `Bundle.main.infoDictionary`, which is
    ///   itself optional — hence the optional parameter rather than a forced
    ///   unwrap at the call site.
    init(infoDictionary: [String: Any]?) {
        self.shortVersion = Self.readableString(infoDictionary?[Self.shortVersionKey])
        self.build = Self.readableString(infoDictionary?[Self.buildKey])
    }

    /// One line for the About row.
    ///
    /// The brackets only appear when there is something to put in them. Interpolating
    /// an absent build anyway gives `1.0 ()`, which reads as a truncated string
    /// rather than as a missing value — the specific cosmetic bug this switch kills.
    var displayText: String {
        switch (shortVersion, build) {
        case let (version?, number?):
            return "\(version) (\(number))"
        case let (version?, nil):
            return version
        case let (nil, number?):
            // Possible on a CI build that stamps the build number and leaves
            // MARKETING_VERSION unset. "42" alone would be unreadable; say what it is.
            return "Build \(number)"
        case (nil, nil):
            return Self.unknownText
        }
    }

    /// Bridges one `Any?` into a usable string, or `nil`.
    ///
    /// Three ways a value is treated as absent, and all three happen in the wild:
    /// the key is missing, the value is not a `String` (a plist may hold a number),
    /// or the string is whitespace only — which a build script writing an empty
    /// variable produces, and which would otherwise render as `" ( )"`.
    private static func readableString(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
