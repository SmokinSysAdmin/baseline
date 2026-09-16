import SwiftData
import SwiftUI

/// The insights tab: one window of the ledger at a time, summarised four ways.
///
/// ## Rows come from `@Query`, every figure from the domain layer
/// One query, sorted on a stored primitive with no `#Predicate` (banned project-wide),
/// mapped to snapshots at the top of the file so nothing below holds a `@Model` object.
/// `CashflowSummaryCalculator` and `CategoryBreakdownCalculator` then do the arithmetic
/// in the layer that has unit tests for it, and both narrow the ledger to the window
/// themselves — which is why the query is the whole ledger rather than a slice.
///
/// ## Why the scope selector and the stepper are separate controls
/// They answer different questions: the selector picks how *wide* the window is, the
/// stepper moves it. Folding them together — a single list of "this week, last week,
/// this month…" — stops being usable the moment a user wants the week before last.
struct InsightsView: View {

    @Environment(AppEnvironment.self) private var appEnvironment

    /// Newest first, so the order is deterministic; every calculator filters by date
    /// itself.
    @Query(sort: \TransactionRecord.date, order: .reverse)
    private var records: [TransactionRecord]

    @State private var viewModel = InsightsViewModel()

    private var snapshots: [TransactionSnapshot] {
        TransactionMapper.snapshots(from: records)
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            content
        }
        .navigationTitle("Insights")
        // `initial: true` so the first body pass hands the ledger over; assigning an
        // equal array is a no-op, so this cannot loop.
        .onChange(of: snapshots, initial: true) { _, updated in
            viewModel.replaceSnapshots(updated, calendar: appEnvironment.calendar)
        }
    }

    // MARK: - Content

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                ScopeSelector(titles: viewModel.scopeTitles, selectedIndex: scopeBinding)

                periodStepper

                if viewModel.hasNoActivity {
                    quietPeriodCard
                } else {
                    IncomeExpenseCard(
                        summary: viewModel.summary,
                        currencyCode: viewModel.displayCurrencyCode,
                        balancesHidden: appEnvironment.balancesHidden
                    )

                    CashflowBarChart(buckets: viewModel.chartBuckets, scope: viewModel.scope)

                    CategoryBreakdownSection(
                        breakdown: viewModel.expenseBreakdown,
                        currencyCode: viewModel.displayCurrencyCode,
                        balancesHidden: appEnvironment.balancesHidden
                    )
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.l)
        }
    }

    /// The selector's binding.
    ///
    /// Built by hand rather than `$viewModel.scopeIndex` so the write goes through the
    /// view model's clamping setter — the control can only ever send a legal index
    /// today, and the clamp is what keeps that from becoming a trap if it ever changes.
    private var scopeBinding: Binding<Int> {
        Binding(
            get: { viewModel.scopeIndex },
            set: { viewModel.scopeIndex = $0 }
        )
    }

    /// Previous/next over whatever the selected scope is.
    ///
    /// The backward arrow is `chevron.right` turned half a turn: `IconCatalog`'s
    /// utility allowlist carries the right-facing glyph only, and a name off the
    /// allowlist renders as a question mark at runtime with no build error.
    private var periodStepper: some View {
        HStack(spacing: Spacing.m) {
            stepButton(pointsBackward: true, label: "Previous period") {
                viewModel.showPreviousPeriod()
            }

            Text(viewModel.rangeTitle)
                .font(Typography.titleM)
                .foregroundStyle(Palette.textPrimary)
                .frame(maxWidth: .infinity)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)

            stepButton(pointsBackward: false, label: "Next period") {
                viewModel.showNextPeriod()
            }
        }
    }

    private func stepButton(
        pointsBackward: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: IconCatalog.resolved("chevron.right"))
                .rotationEffect(.degrees(pointsBackward ? 180 : 0))
        }
        .buttonStyle(QuietButtonStyle(prominence: .tinted))
        .accessibilityLabel(label)
    }

    /// Shown for a window with no income and no spending at all.
    ///
    /// Deliberately not `EmptyStateView`: this is not an empty *screen*, it is an empty
    /// *period*, and the controls above it are exactly what the user needs in order to
    /// go and find a period with something in it.
    private var quietPeriodCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Nothing recorded in this period")
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)

                Text("No money in and none out between these dates. Step back to a period with entries in it, or widen the window above.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

#Preview {
    NavigationStack { InsightsView() }
        .modelContainer(PreviewSupport.container)
        .environment(PreviewSupport.environment)
        .environment(PreviewSupport.router)
        .preferredColorScheme(.dark)
}
