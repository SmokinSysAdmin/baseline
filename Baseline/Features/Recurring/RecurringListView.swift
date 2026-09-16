import SwiftData
import SwiftUI

/// Which editor the recurring screen currently has up, if any.
///
/// One `Identifiable` enum driving one `.sheet(item:)` rather than a `Bool` plus a
/// selected snapshot: the pair can express "presenting, with nothing selected", and the
/// enum cannot. Same reasoning as `AccountListView`'s sheet route.
private enum RecurringEditorTarget: Identifiable {
    case newRule
    case edit(RecurringRuleSnapshot)

    var id: String {
        switch self {
        case .newRule: return "new"
        case .edit(let rule): return "edit-\(rule.id.uuidString)"
        }
    }

    /// The rule being edited, or `nil` when the target is a new one — exactly the shape
    /// ``RecurringEditorView``'s `existing` parameter takes.
    var snapshot: RecurringRuleSnapshot? {
        switch self {
        case .newRule: return nil
        case .edit(let rule): return rule
        }
    }
}

/// Every recurring rule, grouped by when it is next owed a posting.
///
/// ## Rows come from `@Query`, grouping from the view model
/// One query, sorted on the stored `nextDueDate` column — no `#Predicate` (banned
/// project-wide), no relationship traversal — mapped to snapshots immediately so nothing
/// below this file holds a `@Model` object. `RecurringListViewModel` then regroups them
/// with `RecurrenceScheduler`, which is the authority on when a rule is next due; the
/// sorted column is only a cache and is used here for nothing but a stable fetch order.
///
/// Because every write in this feature saves on the same `mainContext`, posting, pausing
/// and deleting all refresh this list with no reload call anywhere.
///
/// ## Posting is always a tap, never a side effect
/// Each row's Post button posts one occurrence through `RecurringPostingService`, and the
/// screen says in plain words that this writes a real ledger entry. Automatic posting is
/// a per-rule opt-in handled once per foreground by `RootView`, and the footer states how
/// many rules have opted in so that setting is never invisible.
struct RecurringListView: View {

    @Environment(AppEnvironment.self) private var appEnvironment

    /// Watched only so returning from the background re-reads `Date()`. See the
    /// `onChange` pair at the bottom of ``body``.
    @Environment(\.scenePhase) private var scenePhase

    /// Soonest-due first, per the store's cached column. The view model re-derives the
    /// real due dates, so this ordering only has to be deterministic.
    @Query(sort: \RecurringRuleRecord.nextDueDate, order: .forward)
    private var records: [RecurringRuleRecord]

    @State private var viewModel = RecurringListViewModel()
    @State private var editorTarget: RecurringEditorTarget?

    private var snapshots: [RecurringRuleSnapshot] {
        RecurringRuleMapper.snapshots(from: records)
    }

    /// The rule write path.
    ///
    /// `RecurringRuleWriter` is the feature-layer service documented in
    /// `RecurringEditorViewModel.swift`, and it is the only thing on this screen built
    /// from the environment's context. The body never fetches or saves: it hands this to
    /// a view-model method, which is where pause and delete are actually performed.
    private var ruleWriter: RecurringRuleWriter {
        RecurringRuleWriter(context: appEnvironment.modelContext)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Palette.canvas.ignoresSafeArea()
            content
            addButton
        }
        .navigationTitle("Recurring")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New") { editorTarget = .newRule }
                    .font(Typography.label)
                    .foregroundStyle(Palette.brand)
            }
        }
        // The editor is given its own `NavigationStack` here rather than carrying one:
        // a sheet needs a stack for its title and its Cancel/Save toolbar, and a view
        // that brought its own would nest a second stack wherever it is pushed.
        .sheet(item: $editorTarget) { target in
            NavigationStack {
                RecurringEditorView(environment: appEnvironment, existing: target.snapshot)
            }
        }
        // `initial: true` so the first body pass hands the rules over. `now` is refreshed
        // on every hand-over — but a hand-over only happens when the query changes, so
        // this modifier alone cannot keep it honest. Assigning equal arrays is a no-op,
        // so this cannot loop.
        .onChange(of: snapshots, initial: true) { _, updated in
            viewModel.replaceSnapshots(updated, now: Date(), calendar: appEnvironment.calendar)
        }
        // The overnight case, and the only thing that covers it.
        //
        // `onChange(of:initial:)` fires on appearance and then only when the compared
        // value CHANGES, so a list left open with no edits would keep grouping against
        // the instant it was opened — a bill that fell due at midnight would stay under
        // "Later" and each row's "Due today"/"Overdue by 2 days" label and colour would be
        // a day out. Re-reading `Date()` on every return to the foreground kills that, and
        // it also keeps `viewModel.now` in step with `appEnvironment.calendar`, which
        // ``row(for:)`` reads live on every body pass: one calculation must not be built
        // from two different instants.
        //
        // In `onChange` and never in `body`: assigning a fresh `Date()` during view
        // evaluation is the "Modifying state during view update" warning, and every pass
        // would produce a new unequal value and redraw again. `PrivacySettingsView`
        // refreshes biometric availability the same way.
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            viewModel.replaceSnapshots(snapshots, now: Date(), calendar: appEnvironment.calendar)
        }
        .task {
            viewModel.loadReferenceData(
                accounts: appEnvironment.accounts,
                categories: appEnvironment.categories
            )
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            banners

            if viewModel.hasNoRules {
                emptyState
            } else {
                ruleList
            }
        }
    }

    /// A failure and a confirmation can be on screen at once — a post that succeeded
    /// followed by a delete that failed — so both are rendered rather than one winning.
    @ViewBuilder
    private var banners: some View {
        VStack(spacing: Spacing.s) {
            if let errorMessage = viewModel.errorMessage {
                ErrorBanner(message: errorMessage) { viewModel.dismissError() }
            }

            // Info, not failure: "nothing was due yet" is a perfectly ordinary outcome
            // of tapping Post, and colouring it red would read as a broken action.
            if let statusMessage = viewModel.statusMessage {
                ErrorBanner(message: statusMessage, tone: .info) { viewModel.dismissStatus() }
            }
        }
        .padding(.horizontal, Spacing.screenMargin)
        .padding(.bottom, viewModel.errorMessage == nil && viewModel.statusMessage == nil ? 0 : Spacing.s)
    }

    private var emptyState: some View {
        EmptyStateView(
            symbolName: "arrow.triangle.2.circlepath",
            title: "No repeating items yet",
            message: "Rent, a paycheck, a subscription — record one here and this screen keeps track of when it is next owed. Nothing is written to your ledger until you post it.",
            actionTitle: "Add a repeating item"
        ) {
            editorTarget = .newRule
        }
        .frame(maxHeight: .infinity)
    }

    private var ruleList: some View {
        List {
            ForEach(viewModel.populatedGroups) { group in
                SwiftUI.Section {
                    ForEach(viewModel.entries(in: group)) { entry in
                        row(for: entry)
                    }
                } header: {
                    SectionHeader(title: group.title, subtitle: group.subtitle)
                        .listRowInsets(rowInsets)
                }
            }

            SwiftUI.Section {
                postingNote
                    .listRowInsets(rowInsets)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            // Keeps the last row clear of the floating button.
            Color.clear
                .frame(height: Spacing.section)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func row(for entry: RecurringEntry) -> some View {
        UpcomingRow(
            entry: entry,
            balancesHidden: appEnvironment.balancesHidden,
            now: viewModel.now,
            calendar: appEnvironment.calendar,
            onPost: {
                viewModel.post(entry.id, using: appEnvironment.recurringPostingService)
            }
        )
        .listRowInsets(rowInsets)
        .listRowBackground(Palette.canvas)
        .listRowSeparator(.hidden)
        // Tapping the row edits the rule; the Post button inside it keeps its own tap,
        // so the destructive-ish action is never what a stray tap reaches.
        .onTapGesture { editorTarget = .edit(entry.rule) }
        // `allowsFullSwipe: false` so a fast swipe cannot delete a rule on its own.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(entry.rule.isActive ? "Pause" : "Resume") {
                viewModel.setActive(entry.id, isActive: !entry.rule.isActive, using: ruleWriter)
            }
            .tint(Palette.brand)

            Button("Delete", role: .destructive) {
                viewModel.delete(entry.id, using: ruleWriter)
            }
        }
    }

    /// What posting actually does, and how many rules do it unasked.
    ///
    /// Stated on the screen rather than buried in the editor: a user should be able to
    /// see at a glance that nothing here writes to their ledger behind their back.
    private var postingNote: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("How posting works")
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                Text("Tapping Post writes a real entry to your ledger, dated the day it was owed — exactly as if you had typed it in. Posting the same occurrence twice adds nothing the second time.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(autoPostingSummary)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var autoPostingSummary: String {
        switch viewModel.autoPostingRuleCount {
        case 0: return "Nothing here posts on its own. Every entry waits for your tap."
        case 1: return "One item is set to post itself when you open the app."
        case let count: return "\(count) items are set to post themselves when you open the app."
        }
    }

    // MARK: - Controls

    /// The one amber control on this screen, floating clear of the list so it stays in
    /// thumb reach however far the list has been scrolled.
    private var addButton: some View {
        Button {
            editorTarget = .newRule
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: IconCatalog.resolved("plus"))
                Text("New item")
            }
            .font(Typography.label)
            .foregroundStyle(Palette.onAccent)
            .padding(.horizontal, Spacing.l)
            .frame(minHeight: Spacing.controlHeight)
            .background(Palette.accent)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.trailing, Spacing.screenMargin)
        .padding(.bottom, Spacing.xl)
        .accessibilityLabel("Add a repeating item")
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(
            top: Spacing.xs,
            leading: Spacing.screenMargin,
            bottom: Spacing.xs,
            trailing: Spacing.screenMargin
        )
    }
}

#Preview {
    NavigationStack { RecurringListView() }
        .modelContainer(PreviewSupport.container)
        .environment(PreviewSupport.environment)
        .environment(PreviewSupport.router)
        .preferredColorScheme(.dark)
}
