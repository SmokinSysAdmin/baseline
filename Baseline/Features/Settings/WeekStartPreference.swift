import Foundation

/// The three answers a user can give to "which day does your week start on?".
///
/// ## Why three and not a `Bool`
///
/// ``SettingsStore/weekStartsOnMonday`` is `Bool?`, where **`nil` means "follow the
/// locale"**, and this enum is the UI's half of that contract. A `Toggle` cannot
/// express three values, so a toggle-shaped week-start control has to invent one:
/// it writes `false` for "off". `false` is not "follow the locale" — it is *Sunday,
/// everywhere, forever*. The locale is never consulted again, the two states are
/// indistinguishable in a `Bool`-shaped UI, and there is no way back from inside
/// the app.
///
/// That is not a cosmetic bug. `AppEnvironment.calendar` applies this preference to
/// every date calculation in the app, so a wrongly-pinned week start silently moves
/// every week-scoped budget window and every week-scoped insight range by a day —
/// for a user in Germany who never touched the setting.
///
/// ## Why the mapping lives here and not at the call site
///
/// So there is exactly one place that knows `nil → automatic`, `false → sunday`,
/// `true → monday`. A second copy of that mapping in a view is a second place to get
/// the `false`/`nil` distinction wrong, and it would get it wrong silently.
enum WeekStartPreference: CaseIterable, Equatable, Sendable {

    /// Let `Locale.current` decide. The default, and recoverable — picking this
    /// removes the stored override rather than storing a value.
    case automatic

    /// Explicitly Sunday, regardless of region.
    case sunday

    /// Explicitly Monday, regardless of region.
    case monday

    /// Label for a segment of the choice control.
    var displayName: String {
        switch self {
        case .automatic: return "Automatic"
        case .sunday: return "Sunday"
        case .monday: return "Monday"
        }
    }

    /// What gets written to ``SettingsStore/weekStartsOnMonday``.
    ///
    /// ``automatic`` maps to `nil`, which `UserDefaultsSettingsStore` turns into a
    /// `removeObject(forKey:)` rather than a stored `false`. That is the whole point
    /// of the type.
    var storedValue: Bool? {
        switch self {
        case .automatic: return nil
        case .sunday: return false
        case .monday: return true
        }
    }

    /// Reads a stored value back. Total, so there is no failure case to handle at
    /// the call site and no default to duplicate.
    init(stored: Bool?) {
        switch stored {
        case .none: self = .automatic
        case .some(false): self = .sunday
        case .some(true): self = .monday
        }
    }
}
