import Foundation

/// The colour scheme the user asked for.
///
/// `String`-backed so it survives a round trip through `UserDefaults` as a
/// readable value rather than as an integer nobody can interpret when looking at
/// a preferences dump. Raw values are lowercase and must never be renamed: a
/// rename silently resets every installed user's preference to the fallback.
enum AppAppearance: String, CaseIterable, Equatable, Sendable {

    /// Follow the system setting.
    case system
    /// Force light.
    case light
    /// Force dark.
    case dark

    /// What a fresh install gets, and what an unreadable stored value falls back
    /// to.
    ///
    /// Dark, not `.system`. The palette is designed dark-first — a deep ink
    /// canvas with teal-leaning surfaces — and the light mapping exists so the
    /// app is not unusable for someone who insists on it, not because light is
    /// an equal citizen. Defaulting to `.system` would mean the majority of new
    /// users meet the app in its weaker half.
    ///
    /// Named `fallback` rather than `default` so no call site needs backticks.
    static let fallback: AppAppearance = .dark

    /// Label for a picker row.
    var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// Everything the app remembers between launches that is *not* user data.
///
/// ## Why a protocol over a concrete `UserDefaults` wrapper
///
/// Two reasons, both about tests. First, a test that drives the app-lock state
/// machine must be able to assert that a preference was written without touching
/// the process-wide `UserDefaults.standard` — otherwise one test leaks into the
/// next and the suite passes or fails depending on order. Second, the state
/// machine's rules are about *persistence*, not about `UserDefaults`: "forcing
/// the lock preference off when biometrics are unavailable" is a rule worth
/// pinning with an assertion, and an in-memory double makes that a one-line
/// check.
///
/// ## Why `AnyObject`
///
/// The store is deliberately a reference type. Several owners hold the same
/// store — the app-lock controller, the settings screen, the root view's
/// appearance modifier — and they must all see each other's writes. A `struct`
/// store would hand each owner an independent copy, and a preference toggled in
/// Settings would not reach the controller holding its own snapshot. This is the
/// one place in the app where shared mutable state is the requirement rather
/// than the hazard, so the protocol says so out loud.
///
/// Conformers are **not** `Sendable`: the intended use is main-actor only.
protocol SettingsStore: AnyObject {

    /// Whether the Face ID / device-passcode app lock is armed.
    ///
    /// Owned by ``AppLockController``, which forces it back to `false` if the
    /// device turns out to have no biometrics *and* no passcode.
    var appLockEnabled: Bool { get set }

    /// Balance privacy mode: when `true`, `ShieldedAmountLabel` masks figures.
    ///
    /// Independent of ``appLockEnabled`` on purpose. Hiding balances over your
    /// shoulder and requiring Face ID to open the app are different needs, and a
    /// user who wants one very often does not want the other.
    var balancesHidden: Bool { get set }

    /// Requested colour scheme. Defaults to ``AppAppearance/fallback``.
    var appearance: AppAppearance { get set }

    /// Week-start override, where **`nil` means "follow the locale"**.
    ///
    /// Three-valued rather than two-valued deliberately. `Locale.current`
    /// already knows that a Canadian week starts on Sunday and a German one on
    /// Monday, and the date layer supports both, so the useful default is "don't
    /// second-guess the locale". A plain `Bool` cannot express that: `false`
    /// would mean "Sunday, everywhere, forever", which is wrong for most of the
    /// world, and there would be no way to tell a user who deliberately chose
    /// Sunday from one who never opened the setting. `nil` keeps the locale in
    /// charge until the user overrides it once, after which their choice sticks.
    var weekStartsOnMonday: Bool? { get set }

    /// Highest data-seed version that has run. `0` on a fresh install.
    var seedVersion: Int { get set }
}
