import SwiftUI

/// Maps the stored appearance preference onto the value
/// `View.preferredColorScheme(_:)` wants.
///
/// ## Why this is a separate file and not a member of `AppAppearance`
///
/// ``AppAppearance`` is declared in `Baseline/Settings/SettingsStore.swift`, which
/// imports Foundation and nothing else — deliberately, because the settings store
/// is read before any UI exists and is exercised by tests that have no UI stack at
/// all. Adding a `ColorScheme` member there would drag `SwiftUI` into that file and
/// into every target that links it. An extension in the feature that actually
/// applies the preference keeps the storage layer where it is.
extension AppAppearance {

    /// The scheme to force, or `nil` to follow the system.
    ///
    /// `nil` is not "no opinion by accident" — it is the documented way to tell
    /// SwiftUI to stop overriding, and it is the only correct rendering of
    /// ``AppAppearance/system``. Returning `.dark` there instead would make the
    /// System option a second, mislabelled Dark.
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
