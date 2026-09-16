import SwiftUI

/// The budget form: what it is called, when it runs, what it caps, and a limit per
/// category.
///
/// ## Why the months are stepped rather than picked from a calendar
/// A budget is keyed to a month, not to a day — `MonthKey` exists precisely so that
/// concept never has to be improvised from a truncated `Date`. A `DatePicker` would
/// hand back a day the user did not mean to choose, and someone setting a budget for
/// "March" would have to pick an arbitrary date inside it. Two arrows and a month
/// name say exactly as much and cannot express anything invalid.
///
/// ## Why the category picker is the ledger's own
/// ``CategoryPickerView`` already searches case- and diacritic-insensitively and
/// already refuses archived categories. Reusing it means a user who finds "Café" in
/// the ledger finds it here too, rather than meeting a second, subtly different
/// search.
struct BudgetEditorView: View {

    @Environment(\.dismiss) private var dismiss

    /// Read for its calendar only: month titles must be resolved in the same
    /// calendar the reports are, including the user's week-start override and the
    /// current time zone.
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var viewModel: BudgetEditorViewModel
    @State private var isPresentingCategoryPicker = false

    /// - Parameters:
    ///   - environment: The app's assembled dependencies.
    ///   - month: The month a new budget starts in.
    ///   - existing: The budget to edit, or `nil` to create one.
    init(environment: AppEnvironment, month: MonthKey, existing: BudgetSnapshot? = nil) {
        _viewModel = State(
            initialValue: BudgetEditorViewModel(
                existing: existing,
                month: month,
                budgetService: environment.budgetService,
                categories: environment.categories
            )
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if let errorMessage = viewModel.errorMessage {
                        ErrorBanner(message: errorMessage) { viewModel.dismissError() }
                    }

                    nameCard
                    scheduleCard
                    totalLimitCard
                    limitsCard

                    SurfaceCard {
                        ColorPickerGrid(selectionHex: $viewModel.colorHex)
                    }
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
            }
            .background(Palette.canvas)
            .navigationTitle(viewModel.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if viewModel.save() { dismiss() }
                    }
                    .disabled(!viewModel.canSave)
                }
            }
            .sheet(isPresented: $isPresentingCategoryPicker) {
                CategoryPickerView(
                    categories: viewModel.availableCategories,
                    selectedID: nil
                ) { categoryID in
                    viewModel.addLimit(categoryID: categoryID)
                }
            }
            .task {
                viewModel.loadReferenceData()
            }
        }
    }

    // MARK: - Cards

    private var nameCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                fieldLabel("Name")

                TextField("Monthly essentials, Eating out…", text: $viewModel.name)
                    .font(Typography.body)
                    .foregroundStyle(Palette.textPrimary)
                    .textInputAutocapitalization(.sentences)

                fieldError(viewModel.nameErrorMessage)
            }
        }
    }

    private var scheduleCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                fieldLabel("Starts")

                BudgetMonthStepper(
                    title: BudgetStyle.monthTitle(viewModel.startMonth, calendar: appEnvironment.calendar),
                    onPrevious: { viewModel.startMonth = viewModel.startMonth.previous },
                    onNext: { viewModel.startMonth = viewModel.startMonth.next }
                )

                Toggle(isOn: $viewModel.repeatsMonthly) {
                    VStack(alignment: .leading, spacing: Spacing.hair) {
                        Text("Repeat every month")
                            .font(Typography.label)
                            .foregroundStyle(Palette.textPrimary)

                        Text(viewModel.repeatsMonthly
                             ? "The same limits apply to every month from the start month on."
                             : "The limits apply to the start month only.")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Palette.brand)

                if viewModel.repeatsMonthly {
                    endMonthControls
                }

                fieldError(viewModel.monthErrorMessage)
            }
        }
    }

    /// The optional end month. Turning the toggle on seeds it from the start month,
    /// which is the only value guaranteed not to be before it — a budget that opened
    /// with an already-invalid range would show an error nobody caused.
    @ViewBuilder
    private var endMonthControls: some View {
        Toggle(isOn: endMonthToggle) {
            Text("Stop after a certain month")
                .font(Typography.label)
                .foregroundStyle(Palette.textPrimary)
        }
        .tint(Palette.brand)

        if let endMonth = viewModel.endMonth {
            BudgetMonthStepper(
                title: BudgetStyle.monthTitle(endMonth, calendar: appEnvironment.calendar),
                onPrevious: { viewModel.endMonth = endMonth.previous },
                onNext: { viewModel.endMonth = endMonth.next }
            )
        }
    }

    private var endMonthToggle: Binding<Bool> {
        Binding(
            get: { viewModel.endMonth != nil },
            set: { isOn in viewModel.endMonth = isOn ? viewModel.startMonth : nil }
        )
    }

    private var totalLimitCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Toggle(isOn: $viewModel.hasTotalLimit) {
                    VStack(alignment: .leading, spacing: Spacing.hair) {
                        Text("Cap the whole budget")
                            .font(Typography.label)
                            .foregroundStyle(Palette.textPrimary)

                        Text("Without a cap, the budget's limit is simply the category limits added up.")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Palette.brand)

                if viewModel.hasTotalLimit {
                    HStack(spacing: Spacing.s) {
                        Text(viewModel.currencyCode)
                            .font(Typography.numericCaption)
                            .foregroundStyle(Palette.textTertiary)

                        TextField("0.00", text: $viewModel.totalLimitText)
                            .font(Typography.numeric)
                            .foregroundStyle(Palette.textPrimary)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                            .accessibilityLabel("Overall limit")
                    }
                }

                fieldError(viewModel.totalLimitErrorMessage)
            }
        }
    }

    private var limitsCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                SectionHeader(
                    title: "Category limits",
                    subtitle: "One limit per category, per month"
                )

                if viewModel.limitRows.isEmpty {
                    Text("Add the categories you want to watch. A budget needs at least one — there is nothing to measure otherwise.")
                        .font(Typography.body)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(viewModel.limitRows) { row in
                        CategoryLimitRow(
                            categoryName: row.categoryName,
                            symbolName: row.symbolName,
                            tint: LedgerStyle.tint(forHex: row.colorHex),
                            currencySymbol: viewModel.currencyCode,
                            amountText: amountBinding(for: row.categoryID),
                            onRemove: { viewModel.removeLimit(categoryID: row.categoryID) }
                        )
                    }
                }

                Button("Add a category") { isPresentingCategoryPicker = true }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(viewModel.availableCategories.isEmpty)

                if viewModel.availableCategories.isEmpty && !viewModel.categories.isEmpty {
                    Text("Every category that can hold spending already has a limit here.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                }

                fieldError(viewModel.limitsErrorMessage)
            }
        }
    }

    // MARK: - Pieces

    /// A binding onto one category's amount.
    ///
    /// Built by hand rather than with `$viewModel.something[id]`: the amounts live in
    /// a dictionary of `MoneyInputBuffer`s so the view model owns the digit-only
    /// parsing, and a subscript binding would hand the view a `String` the model had
    /// no chance to sanitise.
    private func amountBinding(for categoryID: UUID) -> Binding<String> {
        Binding(
            get: { viewModel.amountText(for: categoryID) },
            set: { viewModel.setAmountText($0, for: categoryID) }
        )
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(Typography.caption)
            .foregroundStyle(Palette.textTertiary)
    }

    @ViewBuilder
    private func fieldError(_ message: String?) -> some View {
        if let message {
            Text(message)
                .font(Typography.caption)
                .foregroundStyle(Palette.negative)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    BudgetEditorView(
        environment: PreviewSupport.environment,
        month: MonthKey(year: 2025, month: 3)
    )
    .modelContainer(PreviewSupport.container)
    .environment(PreviewSupport.environment)
    .preferredColorScheme(.dark)
}
