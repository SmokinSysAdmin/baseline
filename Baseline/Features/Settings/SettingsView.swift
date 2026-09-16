import Foundation
import SwiftData
import SwiftUI

/// The Settings root: four sections that either link somewhere or change one
/// preference, and nothing that edits data in place.
///
/// ## Why the counts come from `@Query` and not from a repository call
///
/// Three rows say how many accounts, categories and recurring rules exist. Fetching
/// those numbers once — in `.task`, through the repositories — would be correct for
/// exactly as long as the user stays on this screen: push into Accounts, archive
/// one, come back, and the subtitle still claims the old number. Each `@Query` below
/// is the simplest SwiftData offers (a sort on a stored primitive, no `#Predicate`,
/// which is banned project-wide) and re-runs whenever anything saves on the same
/// `mainContext`, so the counts are right without a refresh call anywhere.
///
/// Counting `records.count` rather than mapping to snapshots is the one place this
/// app touches `@Model` objects outside a mapper, and it is deliberate: a count does
/// not read a single property off a record, so there is nothing here that can go
/// stale or trap the way a held reference would.
///
/// ## Why this screen links rather than duplicates
///
/// Accounts, Categories and Recurring all already have full screens with their own
/// editors, delete flows and empty states. A settings screen that grew its own
/// shorter versions of those would be a second implementation of every rule they
/// enforce — and the second one is always the one that forgets that deleting an
/// account has to ask what happens to its transactions.
///
/// ## Why `SettingsRoute.data` is not linked
///
/// The case exists in `AppRoutes.swift`, and there is deliberately no row for it.
/// Nothing in the repository exports, imports or resets anything — CSV import and
/// export are explicitly out of Phase 1 — so a Data row could only lead to a screen
/// with no working controls on it. An unlinked enum case is a to-do; a row that
/// opens an empty screen is a bug report.
struct SettingsView: View {

    @Environment(AppEnvironment.self) private var appEnvironment

    /// The app-lock state machine, held so the privacy subtitle can read its
    /// preference. Nothing on this screen writes to it.
    ///
    /// Passed in rather than read out of the SwiftUI environment, for the reason
    /// `RootView` documents: a non-optional `@Environment` lookup **traps** if an
    /// injection line is ever forgotten, and turns a missed line into a runtime
    /// crash where an initializer parameter would have been a build error. Unlike
    /// `AppEnvironment`, this object is not injected by every preview in the app, so
    /// that is not a hypothetical.
    ///
    /// Storing it loses nothing: `@Observable` tracks the *read*, not how the
    /// reference arrived, so arming the lock inside ``PrivacySettingsView`` and
    /// coming back still re-renders the subtitle underneath the row.
    private let lockController: AppLockController

    /// The user's own ordering, exactly as `SwiftDataAccountRepository` sorts.
    @Query(sort: \AccountRecord.sortIndex, order: .forward)
    private var accountRecords: [AccountRecord]

    @Query(sort: \CategoryRecord.sortIndex, order: .forward)
    private var categoryRecords: [CategoryRecord]

    /// Soonest-due first, matching the list this row links to.
    @Query(sort: \RecurringRuleRecord.nextDueDate, order: .forward)
    private var ruleRecords: [RecurringRuleRecord]

    @State private var viewModel: SettingsViewModel

    /// ``SettingsViewModel`` needs the preference store, which lives on
    /// `AppEnvironment`, and a `@State` property initializer cannot read the
    /// environment — the same constraint, and the same `State(initialValue:)`
    /// answer, as `AccountEditorView`.
    ///
    /// The calendar is left at its default of `.current` on purpose. Passing
    /// `environment.calendar` would look tidier and would be wrong: that calendar
    /// already has the user's week-start override applied, so someone who picked
    /// Monday and then switched back to Automatic would be told "Your region starts
    /// the week on Monday" — their own override, reported back to them as the
    /// locale's answer.
    ///
    /// - Parameters:
    ///   - environment: Supplies the preference store the view model writes through.
    ///   - lockController: Read-only here; see the property's note for why it is a
    ///     parameter and not an environment lookup.
    init(environment: AppEnvironment, lockController: AppLockController) {
        self.lockController = lockController
        _viewModel = State(initialValue: SettingsViewModel(settings: environment.settings))
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            list
        }
        .navigationTitle("Settings")
    }

    private var list: some View {
        List {
            moneySection
            appearanceSection
            privacySection
            aboutSection
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Your money

    private var moneySection: some View {
        SwiftUI.Section {
            SettingsRowLink(
                title: "Accounts",
                subtitle: SettingsViewModel.itemCountLabel(
                    accountRecords.count,
                    singular: "account",
                    plural: "accounts"
                ),
                symbolName: "banknote.fill",
                route: SettingsRoute.accounts
            )
            .settingsRowChrome()

            SettingsRowLink(
                title: "Categories",
                subtitle: SettingsViewModel.itemCountLabel(
                    categoryRecords.count,
                    singular: "category",
                    plural: "categories"
                ),
                symbolName: "tag.fill",
                route: SettingsRoute.categories
            )
            .settingsRowChrome()

            SettingsRowLink(
                title: "Recurring",
                subtitle: SettingsViewModel.itemCountLabel(
                    ruleRecords.count,
                    singular: "recurring item",
                    plural: "recurring items"
                ),
                symbolName: "arrow.triangle.2.circlepath",
                route: SettingsRoute.recurring
            )
            .settingsRowChrome()

            // The honest answer to someone who opened this screen hunting for a
            // global currency setting. There isn't one, there is no conversion
            // anywhere in Phase 1, and saying so here is cheaper than letting them
            // conclude the app lost their money in the wrong currency.
            SettingsFootnote("Amounts follow each account's own currency. Baseline doesn't convert between them.")
                .settingsRowChrome()
        } header: {
            SectionHeader(title: "Your money")
                .settingsHeaderChrome()
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        SwiftUI.Section {
            SettingsChoiceRow(
                title: "Theme",
                options: viewModel.appearanceTitles,
                selectedIndex: appearanceBinding,
                footnote: viewModel.appearanceFootnote(for: appEnvironment.appearance)
            )
            .settingsRowChrome()

            SettingsChoiceRow(
                title: "Week starts on",
                options: viewModel.weekStartTitles,
                selectedIndex: $viewModel.weekStartIndex,
                footnote: viewModel.weekStartFootnote
            )
            .settingsRowChrome()

            SettingsFootnote("The week start moves every week-scoped budget window and every week-scoped insight range with it.")
                .settingsRowChrome()
        } header: {
            SectionHeader(title: "Appearance")
                .settingsHeaderChrome()
        }
    }

    /// The theme's segment index, read from and written to `AppEnvironment`.
    ///
    /// Not `$viewModel.appearanceIndex`, even though that property exists and does
    /// the same mapping. ``SettingsViewModel/appearance`` is a pass-through to the
    /// store with no stored state behind it, so `@Observable` registers no
    /// dependency on it: binding the control there would move the segment and leave
    /// `RootView`'s `.preferredColorScheme` reading the old value until something
    /// unrelated forced a redraw. `AppEnvironment.appearance` is the app-wide
    /// observable mirror, so writing through it changes the whole app at once.
    ///
    /// The index mapping still comes from the view model, where it is tested and
    /// where the out-of-range case returns `nil` instead of trapping.
    private var appearanceBinding: Binding<Int> {
        Binding(
            get: { viewModel.index(of: appEnvironment.appearance) },
            set: { index in
                guard let chosen = viewModel.appearance(at: index) else { return }
                appEnvironment.appearance = chosen
            }
        )
    }

    // MARK: - Privacy & security

    private var privacySection: some View {
        SwiftUI.Section {
            SettingsRowLink(
                title: "App lock & balances",
                // Both halves, always, in a fixed order — so "nothing is on" is
                // distinguishable from "this row has no subtitle". The values are
                // passed rather than read inside the view model because each one has
                // a different owner.
                subtitle: viewModel.privacySummary(
                    isLockEnabled: lockController.isLockEnabled,
                    balancesHidden: appEnvironment.balancesHidden
                ),
                symbolName: "lock.fill",
                route: SettingsRoute.privacy
            )
            .settingsRowChrome()
        } header: {
            SectionHeader(title: "Privacy & security")
                .settingsHeaderChrome()
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        SwiftUI.Section {
            AboutVersionRow()
                .settingsRowChrome()

            SettingsRowLink(
                title: "Where your data lives",
                subtitle: "On this device, and nowhere else",
                symbolName: "info.circle.fill",
                route: SettingsRoute.about
            )
            .settingsRowChrome()
        } header: {
            SectionHeader(title: "About")
                .settingsHeaderChrome()
        }
    }
}

/// The version and build number, as one unselectable row.
///
/// ## Why it lives in this file
///
/// It is used once, by the About section above, and by nothing else. A component
/// file for a row with no parameters and one call site would be a file somebody has
/// to open to discover it does exactly what its name says.
///
/// ## Why the bundle is read here
///
/// ``AppVersionInfo`` deliberately takes a dictionary instead of reaching for
/// `Bundle.main` itself, so that every interesting case — a missing key, a blank
/// value, a non-`String` value — is constructible in a test. That decision is only
/// worth anything if the bundle lookup then happens at exactly one call site, and
/// this is it. The default argument keeps that lookup out of ``SettingsView``'s body
/// while still letting a preview pass a dictionary of its own.
struct AboutVersionRow: View {

    private let info: AppVersionInfo

    init(infoDictionary: [String: Any]? = Bundle.main.infoDictionary) {
        self.info = AppVersionInfo(infoDictionary: infoDictionary)
    }

    var body: some View {
        HStack(spacing: Spacing.m) {
            SymbolBadge(symbolName: "gearshape.fill")

            Text("Version")
                .font(Typography.label)
                .foregroundStyle(Palette.textPrimary)

            Spacer(minLength: Spacing.s)

            Text(info.displayText)
                // Monospaced digits, so "1.0 (12)" and "1.0 (9)" do not jitter the
                // trailing edge between builds.
                .font(Typography.numericCaption)
                .foregroundStyle(Palette.textTertiary)
        }
        .frame(minHeight: Spacing.rowMinHeight)
        // One element, so VoiceOver says "Version, 1.0 (1)" instead of stopping on
        // the word "Version" and then on a bare number.
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        SettingsView(
            environment: PreviewSupport.environment,
            lockController: PreviewSupport.lockController
        )
    }
    .modelContainer(PreviewSupport.container)
    .environment(PreviewSupport.environment)
    .environment(PreviewSupport.router)
    .preferredColorScheme(.dark)
}
