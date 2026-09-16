import Foundation
import Observation

/// The state behind the Settings root: the week-start three-way, the appearance
/// index mapping, and the derived lines the list shows.
///
/// ## Why the week start is a stored mirror and the appearance is not
///
/// This looks inconsistent and is the most deliberate thing in the file.
///
/// `@Observable` can only track *stored* state — a computed property that reads
/// straight through to the settings store registers no dependency, so a control
/// bound to it flips its own knob and nothing else on screen notices. Every
/// preference therefore needs exactly **one** observable owner, and the rule is:
/// whoever already owns it, keeps it.
///
/// * **Week start** has no owner anywhere else. `AppEnvironment.calendar` is
///   computed fresh on every read and is documented as explicitly *not*
///   observable, precisely so nothing depends on a cached copy. So this view model
///   is the owner, and ``weekStart`` is a stored mirror written through to the
///   store.
/// * **Appearance** already has an owner: `AppEnvironment.appearance`, the
///   app-wide observable mirror that `RootView` reads to apply
///   `.preferredColorScheme`. A second stored mirror here would be two observable
///   owners of one value — exactly the bug `AppEnvironment.balancesHidden`'s
///   documentation describes, where the settings screen and the rest of the app
///   disagree about the current theme until something forces a redraw. So
///   ``appearance`` is a plain pass-through to the store: correct to read, correct
///   to write, and *not* what the view binds to for live updates. The view binds
///   to `appEnvironment.appearance` and uses ``index(of:)`` / ``appearance(at:)``
///   for the mapping.
///
/// ## Why the calendar is injected
///
/// ``weekStartFootnote`` has to tell the user what "Automatic" actually resolves
/// to on their device, which means reading `Calendar.firstWeekday`. Reading
/// `Calendar.current` inline would make that sentence depend on the CI runner's
/// region — a test that passes in one time zone and fails in another.
@Observable
@MainActor
final class SettingsViewModel {

    private let settings: any SettingsStore

    /// The calendar whose `firstWeekday` the "Automatic" footnote describes.
    private let calendar: Calendar

    /// Mirror of ``SettingsStore/weekStartsOnMonday``, as a three-valued preference.
    ///
    /// Stored, so `@Observable` can see it — see the type-level note. Nothing else
    /// in the app mirrors this preference, so this is the single owner and writing
    /// `settings.weekStartsOnMonday` directly from anywhere else would desync it.
    private var weekStartMirror: WeekStartPreference

    /// - Parameters:
    ///   - settings: The shared, reference-typed preference store.
    ///   - calendar: Used only to describe what "Automatic" resolves to. Defaults
    ///     to `.current`, which is what the app wants and what tests override.
    init(settings: any SettingsStore, calendar: Calendar = .current) {
        self.settings = settings
        self.calendar = calendar
        self.weekStartMirror = WeekStartPreference(stored: settings.weekStartsOnMonday)
    }

    // MARK: - Appearance

    /// The stored appearance preference.
    ///
    /// A pass-through, not a mirror: `AppEnvironment.appearance` is the observable
    /// owner. Reading here is always current because it goes to the store every
    /// time; writing here persists but does **not** notify observers, which is why
    /// the theme control writes through `AppEnvironment` instead.
    var appearance: AppAppearance {
        get { settings.appearance }
        set { settings.appearance = newValue }
    }

    /// Segment titles for the theme control, derived from the enum.
    ///
    /// Never a hand-written array: a literal `["System", "Light", "Dark"]` keeps
    /// compiling the day a case is added or reordered, and silently mislabels every
    /// segment from then on.
    var appearanceTitles: [String] {
        AppAppearance.allCases.map(\.displayName)
    }

    /// The selected segment, as `ScopeSelector`'s `Binding<Int>` needs it.
    var appearanceIndex: Int {
        get { index(of: appearance) }
        set {
            guard let chosen = self.appearance(at: newValue) else { return }
            appearance = chosen
        }
    }

    /// Position of an appearance in ``appearanceTitles``.
    ///
    /// `firstIndex(of:)` rather than a `switch`, so the order can only ever be
    /// `allCases`' order — the same order the titles were built from.
    func index(of appearance: AppAppearance) -> Int {
        AppAppearance.allCases.firstIndex(of: appearance) ?? 0
    }

    /// The appearance at a segment index, or `nil` when the index is out of range.
    ///
    /// Optional rather than subscripting directly: `ScopeSelector` hands back
    /// whatever index it was built with, and an out-of-range read is an array trap
    /// — a crash in a settings screen, caused by nothing the user did wrong. A
    /// `nil` means "ignore this", which is the only sane response.
    func appearance(at index: Int) -> AppAppearance? {
        let cases = AppAppearance.allCases
        guard cases.indices.contains(index) else { return nil }
        return cases[index]
    }

    /// The honest caveat under the theme control, or `nil`.
    ///
    /// Only Light gets one. The palette is drawn dark-first — a deep ink canvas
    /// with teal-leaning surfaces — and `AppAppearance.fallback` already says in
    /// code that light "exists so the app is not unusable for someone who insists
    /// on it, not because light is an equal citizen". Saying that out loud once, at
    /// the moment the user picks it, is better than letting them discover it and
    /// conclude the app is broken.
    func appearanceFootnote(for appearance: AppAppearance) -> String? {
        switch appearance {
        case .light:
            return "Baseline is drawn dark-first. Light works, but the colours were chosen for the dark canvas."
        case .system, .dark:
            return nil
        }
    }

    // MARK: - Week start

    /// Which day the week starts on, as the user asked for it.
    ///
    /// Writing ``WeekStartPreference/automatic`` **removes** the stored override
    /// rather than writing `false` — see ``WeekStartPreference`` for why those are
    /// not the same value and why confusing them is unrecoverable from inside the
    /// app.
    var weekStart: WeekStartPreference {
        get { weekStartMirror }
        set {
            weekStartMirror = newValue
            settings.weekStartsOnMonday = newValue.storedValue
        }
    }

    /// Segment titles for the week-start control, derived from the enum.
    var weekStartTitles: [String] {
        WeekStartPreference.allCases.map(\.displayName)
    }

    /// The selected segment, for `ScopeSelector`.
    var weekStartIndex: Int {
        get { WeekStartPreference.allCases.firstIndex(of: weekStart) ?? 0 }
        set {
            let cases = WeekStartPreference.allCases
            guard cases.indices.contains(newValue) else { return }
            weekStart = cases[newValue]
        }
    }

    /// What "Automatic" resolves to right now, or `nil` for the explicit choices.
    ///
    /// Automatic is the only option whose effect is invisible: Sunday and Monday say
    /// what they do, but "Automatic" tells the user nothing about which day their
    /// budgets and insight ranges will actually start on. So the footnote answers
    /// that, from the calendar rather than from a guess.
    ///
    /// Once an explicit day is chosen the locale's own answer is no longer relevant,
    /// and repeating it underneath a contradicting selection reads as a bug.
    var weekStartFootnote: String? {
        guard weekStart == .automatic else { return nil }

        // `Calendar.firstWeekday` is 1-based with 1 == Sunday, matching
        // `DateComponents.weekday`.
        let index = calendar.firstWeekday - 1
        guard Self.weekdayNames.indices.contains(index) else {
            // Unreachable for a Gregorian calendar, but `firstWeekday` is a plain
            // `Int` and a malformed one must not trap a settings screen.
            return "Your region decides which day the week starts on."
        }
        return "Your region starts the week on \(Self.weekdayNames[index])."
    }

    /// English weekday names, hardcoded.
    ///
    /// `Calendar.weekdaySymbols` is the tempting alternative and it is wrong here:
    /// it is localised, while every other string in this app is English (multi-language
    /// localisation is explicitly out of Phase 1 scope), so it would produce
    /// "Your region starts the week on Sonntag." inside an otherwise English
    /// sentence. It also depends on the calendar's `locale`, which is unset for a
    /// hand-built `Calendar(identifier:)` — making the footnote's wording depend on
    /// the CI runner rather than on the test's input.
    private static let weekdayNames = [
        "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"
    ]

    // MARK: - Derived list copy

    /// The subtitle under the Privacy & security row.
    ///
    /// Both halves, always, in a fixed order. The alternative — showing only what is
    /// switched *on* — makes "nothing is on" indistinguishable from "this row has no
    /// subtitle", and the one thing this line exists to do is let a user confirm the
    /// lock state without opening the screen.
    ///
    /// Takes both values as parameters rather than reading them: `isLockEnabled` is
    /// owned by ``AppLockController`` and `balancesHidden` by `AppEnvironment`, and
    /// reading either through a third object would mean a copy that can go stale.
    func privacySummary(isLockEnabled: Bool, balancesHidden: Bool) -> String {
        let lock = isLockEnabled ? "App lock on" : "App lock off"
        let balances = balancesHidden ? "Balances hidden" : "Balances visible"
        return "\(lock) · \(balances)"
    }

    /// "No accounts" / "1 account" / "4 accounts".
    ///
    /// `static` because it depends on nothing but its arguments, and one helper
    /// rather than three inline ternaries because "1 accounts" is the kind of thing
    /// that ships.
    static func itemCountLabel(_ count: Int, singular: String, plural: String) -> String {
        switch count {
        case 0: return "No \(plural)"
        case 1: return "1 \(singular)"
        default: return "\(count) \(plural)"
        }
    }
}
