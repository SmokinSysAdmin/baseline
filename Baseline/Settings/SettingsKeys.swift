import Foundation

/// Every `UserDefaults` key the app writes, in one place.
///
/// ## Why a constants file rather than string literals at the call site
///
/// `UserDefaults.standard` is a *shared* namespace: the app, every framework it
/// links, and every future extension all read and write the same dictionary. A
/// bare `"appearance"` or `"seedVersion"` is exactly the sort of key that
/// collides with a dependency, and the symptom of a collision is a preference
/// that silently resets rather than a crash anyone can debug. Every key here is
/// therefore prefixed reverse-DNS-style with `baseline.`.
///
/// The second reason is that a typo in a literal is not a build error. Writing
/// `"baseline.settings.balancesHiden"` in the setter and the correct spelling in
/// the getter produces a flag that never persists, and nothing anywhere reports
/// it. Referencing one constant from both accessors makes that impossible.
enum SettingsKeys {

    /// Whether the Face ID / passcode app lock is armed.
    static let appLockEnabled = "baseline.settings.appLockEnabled"

    /// Whether amounts are masked on screen (balance privacy mode).
    static let balancesHidden = "baseline.settings.balancesHidden"

    /// Raw value of the stored ``AppAppearance``.
    static let appearance = "baseline.settings.appearance"

    /// Week-start override. **Absent means "follow the locale"**, which is why
    /// the store writes and removes this key rather than storing `false` — see
    /// ``SettingsStore/weekStartsOnMonday``.
    static let weekStartsOnMonday = "baseline.settings.weekStartsOnMonday"

    /// Highest data-seed version that has run.
    ///
    /// Deliberately the *same* string as `DataSeeder.seedVersionKey`
    /// (`"baseline.data.seedVersion"`), not a new `baseline.settings.` key.
    /// `DataSeeder` already owns this value and reads it straight out of
    /// `UserDefaults`; giving the settings store a second, differently-named key
    /// for the same concept would mean a store that reports version 0 while the
    /// seeder is convinced it already ran. One concept, one key, two readers.
    static let seedVersion = "baseline.data.seedVersion"
}
