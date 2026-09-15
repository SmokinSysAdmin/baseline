import Foundation

/// A ``SettingsStore`` that keeps everything in memory.
///
/// ## What it is for
///
/// Tests and SwiftUI previews. A test that drives ``AppLockController`` needs to
/// assert that "biometrics unavailable" *wrote* `appLockEnabled = false`, and it
/// needs to do that without the assertion depending on what the last test left
/// behind in `UserDefaults`. Each instance of this class starts from the
/// documented defaults, so every test begins from the same known state.
///
/// A preview needs the same thing for a different reason: a preview that wrote to
/// `UserDefaults.standard` would change the developer's simulator settings every
/// time the canvas refreshed.
///
/// ## Why it lives in the app target, not the test target
///
/// Because previews are compiled as part of the app target and cannot see test
/// code. Keeping the double here means one implementation serves both, rather
/// than a test double in `BaselineTests` and a near-identical preview double in
/// `Baseline` drifting apart.
///
/// Defaults below mirror ``UserDefaultsSettingsStore`` exactly — a double whose
/// defaults differ from the real store is a double that makes tests lie.
final class InMemorySettingsStore: SettingsStore {

    var appLockEnabled: Bool
    var balancesHidden: Bool
    var appearance: AppAppearance
    var weekStartsOnMonday: Bool?
    var seedVersion: Int

    /// Every value is injectable so a test can start from the state it wants to
    /// exercise instead of mutating its way there and obscuring the setup.
    init(
        appLockEnabled: Bool = false,
        balancesHidden: Bool = false,
        appearance: AppAppearance = .fallback,
        weekStartsOnMonday: Bool? = nil,
        seedVersion: Int = 0
    ) {
        self.appLockEnabled = appLockEnabled
        self.balancesHidden = balancesHidden
        self.appearance = appearance
        self.weekStartsOnMonday = weekStartsOnMonday
        self.seedVersion = seedVersion
    }
}
