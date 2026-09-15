import Foundation

/// The shipping ``SettingsStore``: a thin, typed façade over `UserDefaults`.
///
/// ## Why `UserDefaults` and not the Keychain or SwiftData
///
/// None of these values is a secret. `appLockEnabled` is a *preference* about
/// how the UI behaves, not a credential — the actual secret material lives in
/// the Secure Enclave and is never seen by this app. Putting a boolean in the
/// Keychain would add an error-throwing, availability-sensitive API to a code
/// path that runs during view updates, in exchange for no security. SwiftData is
/// equally wrong: these are not records, they are not queried, and they must be
/// readable before the model container is built.
///
/// ## Why the `UserDefaults` instance is injected
///
/// So a test can hand in `UserDefaults(suiteName:)` and assert real persistence
/// without writing into the process-wide standard defaults, which would leak
/// state into every other test and into the developer's own simulator.
///
/// ## Note on the privacy manifest
///
/// `PrivacyInfo.xcprivacy` already declares
/// `NSPrivacyAccessedAPICategoryUserDefaults` with reason `CA92.1` ("access
/// info from the app itself"). That declaration is what makes this class legal
/// to ship, and it stays accurate as long as this type only ever reads and
/// writes keys the app itself owns — see ``SettingsKeys``.
final class UserDefaultsSettingsStore: SettingsStore {

    private let defaults: UserDefaults

    /// - Parameter defaults: The backing store. Injected so tests can use a
    ///   scratch suite; production passes `.standard`.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - App lock

    /// `UserDefaults.bool(forKey:)` returns `false` for a missing key, which is
    /// the correct default here: a fresh install is not locked, because a user
    /// who has never opened Settings has never agreed to be asked for Face ID.
    var appLockEnabled: Bool {
        get { defaults.bool(forKey: SettingsKeys.appLockEnabled) }
        set { defaults.set(newValue, forKey: SettingsKeys.appLockEnabled) }
    }

    // MARK: - Privacy

    /// Also `false` by default: an app that opens with every balance masked looks
    /// broken rather than private.
    var balancesHidden: Bool {
        get { defaults.bool(forKey: SettingsKeys.balancesHidden) }
        set { defaults.set(newValue, forKey: SettingsKeys.balancesHidden) }
    }

    // MARK: - Appearance

    /// Reads through ``AppAppearance/init(rawValue:)`` and falls back rather than
    /// force-unwrapping.
    ///
    /// The stored string can be absent (fresh install) or unrecognised (a build
    /// that once wrote a case since removed, or a synced value from a newer
    /// version). Neither is exceptional and neither should crash, so both land on
    /// ``AppAppearance/fallback``.
    var appearance: AppAppearance {
        get {
            guard
                let raw = defaults.string(forKey: SettingsKeys.appearance),
                let stored = AppAppearance(rawValue: raw)
            else {
                return .fallback
            }
            return stored
        }
        set { defaults.set(newValue.rawValue, forKey: SettingsKeys.appearance) }
    }

    // MARK: - Week start

    /// Three-valued, so the getter must distinguish "absent" from "`false`".
    ///
    /// `bool(forKey:)` cannot do that — it answers `false` for both — so the
    /// getter goes through `object(forKey:)` and bridges with `as?`. Writing
    /// `nil` **removes** the key rather than storing `false`, which is what keeps
    /// "follow the locale" recoverable: a stored `false` would permanently mean
    /// "Sunday", and the user could never get back to locale-driven behaviour.
    var weekStartsOnMonday: Bool? {
        get {
            guard let stored = defaults.object(forKey: SettingsKeys.weekStartsOnMonday) as? Bool else {
                return nil
            }
            return stored
        }
        set {
            if let newValue {
                defaults.set(newValue, forKey: SettingsKeys.weekStartsOnMonday)
            } else {
                defaults.removeObject(forKey: SettingsKeys.weekStartsOnMonday)
            }
        }
    }

    // MARK: - Seeding

    /// `integer(forKey:)` returns `0` for a missing key, which is exactly "never
    /// seeded" — the same convention `DataSeeder` already relies on.
    var seedVersion: Int {
        get { defaults.integer(forKey: SettingsKeys.seedVersion) }
        set { defaults.set(newValue, forKey: SettingsKeys.seedVersion) }
    }
}
