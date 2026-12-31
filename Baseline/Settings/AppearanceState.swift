import Observation

/// The chosen colour scheme, observable, shared by the whole app.
///
/// One instance is owned by ``RootView`` and handed to ``AppEnvironment``, so
/// the scheme applied at the root (which also covers the lock screen and
/// sign-in) and the control in Settings read and write the same value.
///
/// Two separate copies is the bug this fixes: SwiftUI lets an outer
/// `.preferredColorScheme(_:)` override an inner one, and the root's copy was
/// read from the non-observable settings store, so it never changed and the
/// theme control appeared to do nothing until the app was relaunched.
@MainActor
@Observable
final class AppearanceState {

    private let settings: any SettingsStore

    /// Stored, so `@Observable` tracks it; written through to the settings store.
    var appearance: AppAppearance {
        didSet { settings.appearance = appearance }
    }

    init(settings: any SettingsStore) {
        self.settings = settings
        self.appearance = settings.appearance
    }
}
