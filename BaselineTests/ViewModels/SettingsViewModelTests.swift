import Foundation
import PowerSync
import XCTest
@testable import Baseline

/// Behavioural tests for ``SettingsViewModel``.
///
/// Two things in here carry real weight, and the rest is scaffolding around them.
///
/// The first is the **week-start three-way**. `SettingsStore.weekStartsOnMonday` is
/// `Bool?` where `nil` means "follow the locale", and the single most damaging bug
/// this screen can ship is writing `false` when the user picks Automatic: a stored
/// `false` permanently means *Sunday*, the locale is never consulted again, and
/// there is no way back from inside the app because both values look identical to
/// a `Bool`-shaped UI. `testSelectingAutomatic…` is the assertion that kills it.
///
/// The second is that the view model adds **no defaults of its own**. Appearance has
/// exactly one documented fallback, on ``AppAppearance/fallback``, and a second
/// one hidden in a view model would mean two places to change and one of them
/// forgotten.
///
/// Every calendar is injected from ``TestCalendar`` so the week-start footnote does
/// not depend on the CI runner's locale.
///
/// ## Why ``AppEnvironment``'s two mirrors are tested here
///
/// The theme control does **not** bind to ``SettingsViewModel/appearance`` and the
/// balance switch binds to no view model at all: both go through ``AppEnvironment``,
/// where the *observable* copy of each preference lives. `@Observable` can only track
/// stored state, so a pass-through to the store registers no dependency, and a control
/// bound to one moves its own knob while the screen behind it keeps the old value.
/// Those mirrors are part of this feature's contract, so the assertions belong here.
@MainActor
final class SettingsViewModelTests: XCTestCase {

    // MARK: - Helpers

    /// Returns the subject and the store behind it, so every test can assert on
    /// what was *persisted* rather than only on what the mirror says.
    private func makeSubject(
        appearance: AppAppearance = .fallback,
        weekStartsOnMonday: Bool? = nil,
        calendar: Calendar = TestCalendar.utcSundayFirst
    ) -> (SettingsViewModel, InMemorySettingsStore) {
        let store = InMemorySettingsStore(
            appearance: appearance,
            weekStartsOnMonday: weekStartsOnMonday
        )
        let viewModel = SettingsViewModel(settings: store, calendar: calendar)
        return (viewModel, store)
    }

    // MARK: - Appearance

    func testInitReadsTheStoredAppearance() {
        let (viewModel, _) = makeSubject(appearance: .light)

        XCTAssertEqual(viewModel.appearance, .light)
    }

    func testWritingTheAppearancePersistsIt() {
        let (viewModel, store) = makeSubject(appearance: .dark)

        viewModel.appearance = .system

        XCTAssertEqual(
            store.appearance, .system,
            "the theme control is the only place this preference is edited; if it does not reach the store nothing does"
        )
    }

    /// Proves the view model contributes no default of its own: a store that has
    /// never been written reports ``AppAppearance/fallback``, and that value passes
    /// straight through.
    func testAStoreWithNoStoredAppearanceYieldsTheDocumentedFallback() {
        let store = InMemorySettingsStore()
        let viewModel = SettingsViewModel(settings: store, calendar: TestCalendar.utcSundayFirst)

        XCTAssertEqual(viewModel.appearance, .dark)
        XCTAssertEqual(
            viewModel.appearance, AppAppearance.fallback,
            "a second default living in the view model would drift from the documented one"
        )
    }

    /// The index is what `ScopeSelector` binds to, so it has to round-trip through
    /// `AppAppearance.allCases` for every case rather than for the one the test
    /// author happened to pick.
    func testAppearanceIndexRoundTripsThroughEveryCase() {
        let (viewModel, _) = makeSubject()

        for (index, expected) in AppAppearance.allCases.enumerated() {
            viewModel.appearanceIndex = index
            XCTAssertEqual(viewModel.appearance, expected)
            XCTAssertEqual(viewModel.appearanceIndex, index)
        }
    }

    /// `ScopeSelector` hands back whatever index it was built with, and the titles
    /// array is derived — but an out-of-range write must still be a no-op rather
    /// than an array trap, because the crash would be in a settings screen where
    /// nothing the user did was wrong.
    func testAnOutOfRangeAppearanceIndexIsIgnoredRatherThanTrapping() {
        let (viewModel, store) = makeSubject(appearance: .dark)

        viewModel.appearanceIndex = AppAppearance.allCases.count
        viewModel.appearanceIndex = -1

        XCTAssertEqual(viewModel.appearance, .dark)
        XCTAssertEqual(store.appearance, .dark)
    }

    /// The titles come from the enum, never from a hand-written array that would
    /// silently mis-label every row the day a case is added.
    func testAppearanceTitlesComeFromTheEnumItself() {
        let (viewModel, _) = makeSubject()

        XCTAssertEqual(viewModel.appearanceTitles, AppAppearance.allCases.map(\.displayName))
    }

    /// Light is supported but is not an equal citizen — the palette is drawn
    /// dark-first — and the screen says so rather than letting the user discover it.
    func testOnlyTheLightAppearanceCarriesAFootnote() {
        let (viewModel, _) = makeSubject()

        XCTAssertNil(viewModel.appearanceFootnote(for: .dark))
        XCTAssertNil(viewModel.appearanceFootnote(for: .system))
        XCTAssertNotNil(
            viewModel.appearanceFootnote(for: .light),
            "choosing light should come with the honest caveat, not a surprise"
        )
    }

    // MARK: - Week start (reading)

    func testAnAbsentWeekStartOverrideReadsAsAutomatic() {
        let (viewModel, _) = makeSubject(weekStartsOnMonday: nil)

        XCTAssertEqual(
            viewModel.weekStart, .automatic,
            "nil means 'follow the locale'; reading it as Sunday would silently override every locale that starts on Monday"
        )
    }

    func testAStoredFalseReadsAsSunday() {
        let (viewModel, _) = makeSubject(weekStartsOnMonday: false)

        XCTAssertEqual(viewModel.weekStart, .sunday)
    }

    func testAStoredTrueReadsAsMonday() {
        let (viewModel, _) = makeSubject(weekStartsOnMonday: true)

        XCTAssertEqual(viewModel.weekStart, .monday)
    }

    // MARK: - Week start (writing)

    /// The highest-value test in this file.
    ///
    /// A `Bool`-shaped control cannot express "follow the locale", so the obvious
    /// implementation writes `false` for Automatic. That is not the same value: a
    /// stored `false` means *Sunday, forever, everywhere*, the locale is never
    /// consulted again, and nothing in the UI can tell the two apart afterwards.
    /// Automatic must **remove** the key.
    func testSelectingAutomaticRemovesTheStoredOverrideRatherThanStoringFalse() {
        let (viewModel, store) = makeSubject(weekStartsOnMonday: true)

        viewModel.weekStart = .automatic

        XCTAssertNil(
            store.weekStartsOnMonday,
            "storing false for Automatic permanently pins the week to Sunday with no way back"
        )
        XCTAssertEqual(viewModel.weekStart, .automatic)
    }

    /// The other half of the same rule: a user who *deliberately* picks Sunday must
    /// get a stored `false`, not an absent key, or their choice evaporates the
    /// moment they travel to a Monday-first region.
    func testSelectingSundayStoresFalseRatherThanRemovingTheKey() {
        let (viewModel, store) = makeSubject(weekStartsOnMonday: nil)

        viewModel.weekStart = .sunday

        XCTAssertEqual(store.weekStartsOnMonday, false)
    }

    func testSelectingMondayStoresTrue() {
        let (viewModel, store) = makeSubject(weekStartsOnMonday: nil)

        viewModel.weekStart = .monday

        XCTAssertEqual(store.weekStartsOnMonday, true)
    }

    func testWeekStartIndexRoundTripsThroughEveryCase() {
        let (viewModel, _) = makeSubject()

        for (index, expected) in WeekStartPreference.allCases.enumerated() {
            viewModel.weekStartIndex = index
            XCTAssertEqual(viewModel.weekStart, expected)
            XCTAssertEqual(viewModel.weekStartIndex, index)
        }
    }

    func testAnOutOfRangeWeekStartIndexIsIgnoredRatherThanTrapping() {
        let (viewModel, store) = makeSubject(weekStartsOnMonday: true)

        viewModel.weekStartIndex = 99

        XCTAssertEqual(viewModel.weekStart, .monday)
        XCTAssertEqual(store.weekStartsOnMonday, true)
    }

    // MARK: - Week start footnote

    /// Automatic is the only option whose effect is invisible, so it is the only one
    /// that needs explaining — and the explanation has to come from the calendar
    /// rather than from a guess.
    func testTheAutomaticFootnoteNamesASundayFirstRegion() {
        let (viewModel, _) = makeSubject(weekStartsOnMonday: nil, calendar: TestCalendar.utcSundayFirst)

        let footnote = viewModel.weekStartFootnote

        XCTAssertNotNil(footnote)
        XCTAssertTrue(
            footnote?.contains("Sunday") == true,
            "the footnote exists to tell the user what Automatic resolves to on their device; found \(footnote ?? "nil")"
        )
    }

    func testTheAutomaticFootnoteNamesAMondayFirstRegion() {
        let (viewModel, _) = makeSubject(weekStartsOnMonday: nil, calendar: TestCalendar.utcMondayFirst)

        let footnote = viewModel.weekStartFootnote

        XCTAssertTrue(
            footnote?.contains("Monday") == true,
            "found \(footnote ?? "nil")"
        )
    }

    /// Once the user has overridden the locale, the locale's own answer is no longer
    /// relevant and repeating it would read as a contradiction.
    func testAnExplicitWeekStartHasNoFootnote() {
        let (viewModel, _) = makeSubject(weekStartsOnMonday: false, calendar: TestCalendar.utcMondayFirst)

        XCTAssertNil(viewModel.weekStartFootnote)

        viewModel.weekStart = .monday
        XCTAssertNil(viewModel.weekStartFootnote)
    }

    /// Saturday-first calendars exist. The footnote must name the real day rather
    /// than collapsing everything that is not Monday into "Sunday".
    func testTheAutomaticFootnoteHandlesARegionThatStartsOnNeitherSundayNorMonday() {
        var saturdayFirst = TestCalendar.utc
        saturdayFirst.firstWeekday = 7
        let (viewModel, _) = makeSubject(weekStartsOnMonday: nil, calendar: saturdayFirst)

        XCTAssertTrue(
            viewModel.weekStartFootnote?.contains("Saturday") == true,
            "found \(viewModel.weekStartFootnote ?? "nil")"
        )
    }

    // MARK: - Privacy summary

    /// The summary is the only thing on the Settings root that says whether the app
    /// is locked, so all four combinations have to be distinguishable at a glance.
    func testPrivacySummaryCoversAllFourCombinations() {
        let (viewModel, _) = makeSubject()

        let lockedVisible = viewModel.privacySummary(isLockEnabled: true, balancesHidden: false)
        let lockedHidden = viewModel.privacySummary(isLockEnabled: true, balancesHidden: true)
        let openVisible = viewModel.privacySummary(isLockEnabled: false, balancesHidden: false)
        let openHidden = viewModel.privacySummary(isLockEnabled: false, balancesHidden: true)

        let all = [lockedVisible, lockedHidden, openVisible, openHidden]
        XCTAssertEqual(
            Set(all).count, 4,
            "two combinations rendering the same sentence would make the row lie about one of them"
        )
        for summary in all {
            XCTAssertFalse(summary.isEmpty)
        }
    }

    func testPrivacySummaryReportsTheLockStateFirstAndTheMaskSecond() {
        let (viewModel, _) = makeSubject()

        XCTAssertEqual(
            viewModel.privacySummary(isLockEnabled: true, balancesHidden: false),
            "App lock on · Balances visible"
        )
        XCTAssertEqual(
            viewModel.privacySummary(isLockEnabled: false, balancesHidden: true),
            "App lock off · Balances hidden"
        )
    }

    // MARK: - Counts

    func testItemCountLabelSwitchesBetweenSingularAndPlural() {
        XCTAssertEqual(SettingsViewModel.itemCountLabel(0, singular: "account", plural: "accounts"), "No accounts")
        XCTAssertEqual(SettingsViewModel.itemCountLabel(1, singular: "account", plural: "accounts"), "1 account")
        XCTAssertEqual(SettingsViewModel.itemCountLabel(4, singular: "account", plural: "accounts"), "4 accounts")
    }

    // MARK: - AppEnvironment mirrors

    func testTheAppearanceMirrorIsSeededFromTheStoreAtInit() throws {
        let fixture = try makeEnvironmentFixture(appearance: .light)

        XCTAssertEqual(
            fixture.environment.appearance, .light,
            "an unseeded mirror would open the app in the fallback scheme and only honour the stored one after the user touched the control"
        )
    }

    func testWritingTheAppearanceMirrorReachesTheStore() throws {
        let fixture = try makeEnvironmentFixture(appearance: .dark)

        fixture.environment.appearance = .light

        XCTAssertEqual(fixture.environment.appearance, .light)
        XCTAssertEqual(
            fixture.store.appearance, .light,
            "the mirror is the only thing the theme control writes; if it does not reach the store the choice is lost at the next launch"
        )
    }

    func testTheThemeControlChangesTheSchemeTheRootApplies() throws {
        let database = PowerSyncDatabase(schema: LedgerSchema.schema, dbFilename: ":memory:")
        let household = UUID()
        let ledger = LedgerContext(
            database: database,
            householdID: household,
            userID: UUID(),
            store: LedgerStore(database: database, householdID: household)
        )
        let store = InMemorySettingsStore(appearance: .dark)
        let rootState = AppearanceState(settings: store)
        let environment = AppEnvironment(
            ledger: ledger,
            session: nil,
            settings: store,
            appearanceState: rootState,
            authenticator: StubAuthenticator()
        )

        environment.appearance = .light

        XCTAssertEqual(
            rootState.appearance, .light,
            "the root applies this value; if Settings writes a different copy the theme never changes on screen"
        )
        XCTAssertEqual(store.appearance, .light)
    }

    func testTheBalancesHiddenMirrorIsSeededFromTheStoreAtInit() throws {
        let fixture = try makeEnvironmentFixture(balancesHidden: true)

        XCTAssertTrue(
            fixture.environment.balancesHidden,
            "a user who left balances masked would see every figure in the app on the first frame after launch"
        )
    }

    func testWritingBalancesHiddenReachesTheStore() throws {
        let fixture = try makeEnvironmentFixture(balancesHidden: false)

        fixture.environment.balancesHidden = true

        XCTAssertTrue(fixture.environment.balancesHidden)
        XCTAssertTrue(
            fixture.store.balancesHidden,
            "the mask would come off by itself on the next launch"
        )
    }

    /// Both mirrors default to the store's own defaults, so neither adds a second
    /// default the day the documented one changes.
    func testAFreshStoreYieldsTheDocumentedDefaultsOnBothMirrors() throws {
        let fixture = try makeEnvironmentFixture()

        XCTAssertEqual(fixture.environment.appearance, AppAppearance.fallback)
        XCTAssertFalse(fixture.environment.balancesHidden)
    }

    // MARK: - AppEnvironment fixture

    /// Everything one mirror test needs.
    private struct EnvironmentFixture {
        let store: InMemorySettingsStore
        let environment: AppEnvironment
    }

    /// Builds an ``AppEnvironment`` over a throwaway in-memory ledger. Nothing is
    /// written to it: the mirrors under test only touch the settings object.
    private func makeEnvironmentFixture(
        appearance: AppAppearance = .fallback,
        balancesHidden: Bool = false
    ) throws -> EnvironmentFixture {
        let database = PowerSyncDatabase(schema: LedgerSchema.schema, dbFilename: ":memory:")
        let household = UUID()
        let ledger = LedgerContext(
            database: database,
            householdID: household,
            userID: UUID(),
            store: LedgerStore(database: database, householdID: household)
        )
        let store = InMemorySettingsStore(
            balancesHidden: balancesHidden,
            appearance: appearance
        )
        let environment = AppEnvironment(
            ledger: ledger,
            session: nil,
            settings: store,
            // Never exercised by these tests; `AppEnvironment` only stores it for
            // the privacy screen to read.
            authenticator: StubAuthenticator()
        )
        return EnvironmentFixture(store: store, environment: environment)
    }
}
