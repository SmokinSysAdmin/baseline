import SwiftUI

/// The recurring-item form: what repeats, how much, how often, from when, and whether it
/// posts itself.
///
/// ## Why there is no `NavigationStack` in here
/// The presenting screen wraps this view in one (see `RecurringListView`'s sheet). A view
/// that carried its own stack would nest a second one anywhere it was pushed instead of
/// presented, and nested stacks swallow toolbars and back buttons. Titles and the
/// Cancel/Save pair are declared here as plain modifiers, which is all a stack needs.
///
/// ## Why the view model is built in `init`
/// ``RecurringEditorViewModel`` needs the writer, both repositories and a calendar, which
/// live on `AppEnvironment`. A `@State` property initializer cannot read the environment,
/// so the caller — which already has it — passes it in and this view seeds its `@State`
/// with `State(initialValue:)`. SwiftUI may re-create this struct many times; only the
/// first value is kept, so a redraw never resets the form.
///
/// ## Why Cancel needs no confirmation
/// Nothing is written until Save: the draft lives in the view model and the writer is
/// never called. Dismissing discards it, which is what cancelling a sheet already means.
struct RecurringEditorView: View {

    @Environment(\.dismiss) private var dismiss

    @State private var viewModel: RecurringEditorViewModel
    @State private var isPresentingAccountPicker = false
    @State private var isPresentingCategoryPicker = false

    /// - Parameters:
    ///   - environment: The app's assembled dependencies.
    ///   - existing: The rule to edit, or `nil` to create one.
    ///   - anchorDate: What a new rule's first occurrence defaults to. Injected with a
    ///     `Date()` default so a preview or a test can pin the day.
    init(environment: AppEnvironment, existing: RecurringRuleSnapshot? = nil, anchorDate: Date = Date()) {
        _viewModel = State(
            initialValue: RecurringEditorViewModel(
                existing: existing,
                anchorDate: environment.calendar.normalizedDayStart(for: anchorDate),
                writer: RecurringRuleWriter(context: environment.modelContext),
                accounts: environment.accounts,
                categories: environment.categories,
                calendar: environment.calendar
            )
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                if let errorMessage = viewModel.errorMessage {
                    ErrorBanner(message: errorMessage) { viewModel.dismissError() }
                }

                nameAndAmountCard
                scheduleCard
                filingCard
                autoPostCard
                summaryCard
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
        .sheet(isPresented: $isPresentingAccountPicker) {
            AccountPickerView(
                accounts: viewModel.selectableAccounts,
                selectedID: viewModel.selectedAccountID
            ) { accountID in
                viewModel.select(accountID: accountID)
            }
        }
        .sheet(isPresented: $isPresentingCategoryPicker) {
            CategoryPickerView(
                categories: viewModel.selectableCategories,
                selectedID: viewModel.selectedCategoryID
            ) { categoryID in
                viewModel.select(categoryID: categoryID)
            }
        }
        .task {
            viewModel.loadReferenceData()
        }
    }

    // MARK: - Name, amount, direction

    private var nameAndAmountCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.l) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    fieldLabel("What repeats")

                    TextField("Rent, paycheck, gym…", text: $viewModel.name)
                        .font(Typography.body)
                        .foregroundStyle(Palette.textPrimary)
                        .textInputAutocapitalization(.sentences)

                    fieldError(viewModel.nameErrorMessage)
                }

                ScopeSelector(titles: ["Expense", "Income"], selectedIndex: kindIndex)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    fieldLabel(viewModel.kind == .expense ? "Amount out, each time" : "Amount in, each time")

                    HStack(spacing: Spacing.s) {
                        Text(viewModel.currencyCode)
                            .font(Typography.numericCaption)
                            .foregroundStyle(Palette.textTertiary)

                        TextField("0.00", text: $viewModel.amountText)
                            .font(Typography.numeric)
                            .foregroundStyle(Palette.textPrimary)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                            .accessibilityLabel("Amount for each occurrence")
                    }

                    fieldError(viewModel.amountErrorMessage)
                }
            }
        }
    }

    /// `ScopeSelector` is index-based so the design system never has to know what a
    /// `TransactionKind` is. The write goes through the view model's `kind` setter — not
    /// through the draft — because flipping the direction is what clears a category that
    /// can no longer tag it.
    private var kindIndex: Binding<Int> {
        Binding(
            get: { viewModel.kind == .expense ? 0 : 1 },
            set: { viewModel.kind = $0 == 0 ? .expense : .income }
        )
    }

    // MARK: - Schedule

    private var scheduleCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                fieldLabel("How often")

                // A menu rather than a segmented control: "Every 2 Weeks" does not fit a
                // quarter of a phone's width, and a truncated cadence is a cadence the
                // user cannot read. `.labelsHidden()` keeps the control to its value,
                // since the caption above already names the field.
                Picker("How often", selection: $viewModel.cadence) {
                    ForEach(RecurrenceCadence.allCases, id: \.self) { cadence in
                        Text(cadence.displayName).tag(cadence)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(Palette.brand)

                DatePicker(selection: $viewModel.anchorDate, displayedComponents: [.date]) {
                    Text("First one due")
                        .font(Typography.label)
                        .foregroundStyle(Palette.textSecondary)
                }
                .datePickerStyle(.compact)
                .tint(Palette.brand)

                endDateControls

                fieldError(viewModel.endDateErrorMessage)
            }
        }
    }

    /// The optional end date. Turning the toggle on seeds it from the first due date,
    /// which is the only value guaranteed not to precede it — a form that opened with an
    /// already-invalid range would show an error nobody caused.
    @ViewBuilder
    private var endDateControls: some View {
        Toggle(isOn: endDateToggle) {
            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text("Stop after a date")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textPrimary)

                Text("Leave this off for something with no end in sight.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Palette.brand)

        if viewModel.endDate != nil {
            DatePicker(selection: endDateValue, in: viewModel.anchorDate..., displayedComponents: [.date]) {
                Text("Last one due")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textSecondary)
            }
            .datePickerStyle(.compact)
            .tint(Palette.brand)
        }
    }

    private var endDateToggle: Binding<Bool> {
        Binding(
            get: { viewModel.endDate != nil },
            set: { isOn in viewModel.endDate = isOn ? viewModel.anchorDate : nil }
        )
    }

    /// A non-optional view onto the optional end date, for `DatePicker`.
    ///
    /// The getter falls back to the anchor rather than to `Date()`: this binding is only
    /// read while the toggle above is on, and a fallback that moved with the clock would
    /// make the control jump if it were ever read a moment early.
    private var endDateValue: Binding<Date> {
        Binding(
            get: { viewModel.endDate ?? viewModel.anchorDate },
            set: { viewModel.endDate = $0 }
        )
    }

    // MARK: - Filing

    private var filingCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.l) {
                choiceRow(
                    title: "Account",
                    value: viewModel.selectedAccount?.name,
                    symbolName: viewModel.selectedAccount?.symbolName,
                    tint: LedgerStyle.tint(forHex: viewModel.selectedAccount?.colorHex ?? "")
                ) {
                    isPresentingAccountPicker = true
                }

                divider

                choiceRow(
                    title: "Category",
                    value: viewModel.selectedCategory?.name,
                    symbolName: viewModel.selectedCategory?.symbolName,
                    tint: LedgerStyle.tint(forHex: viewModel.selectedCategory?.colorHex ?? "")
                ) {
                    isPresentingCategoryPicker = true
                }

                if viewModel.selectedCategory != nil {
                    Button("Clear category") { viewModel.clearCategory() }
                        .buttonStyle(QuietButtonStyle(prominence: .inline))
                }

                divider

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    fieldLabel("Note carried onto every entry")

                    TextField("Optional", text: $viewModel.note)
                        .font(Typography.body)
                        .foregroundStyle(Palette.textPrimary)
                        .autocorrectionDisabled()
                }

                // Both are optional by design — `RecurringPostingService` posts an
                // occurrence with no account rather than dropping it, because the money
                // is real either way — so this says so instead of the form refusing.
                Text("Both are optional. Without them the entry still lands in your ledger, filed as unassigned.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Auto-post

    private var autoPostCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Toggle(isOn: $viewModel.autoPost) {
                    Text("Let this post itself")
                        .font(Typography.label)
                        .foregroundStyle(Palette.textPrimary)
                }
                .tint(Palette.brand)

                Text("Off to begin with, and off is the safer setting. Switched on, anything this item owes is written to your ledger the next time you open the app, without asking. Left off, it waits on this screen until you tap Post.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The schedule in a sentence, so it can be read before it is saved.
    private var summaryCard: some View {
        SurfaceCard(accented: true) {
            Text(viewModel.scheduleSummary)
                .font(Typography.body)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Pieces

    /// One tappable row that opens a picker sheet.
    private func choiceRow(
        title: String,
        value: String?,
        symbolName: String?,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.m) {
                if let symbolName {
                    SymbolBadge(symbolName: symbolName, tint: tint, size: .small)
                }

                Text(title)
                    .font(Typography.label)
                    .foregroundStyle(Palette.textSecondary)

                Spacer(minLength: Spacing.s)

                Text(value ?? "Choose")
                    .font(Typography.label)
                    .foregroundStyle(value == nil ? Palette.textTertiary : Palette.textPrimary)
                    .lineLimit(1)

                Image(systemName: IconCatalog.resolved("chevron.right"))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
            }
            .frame(minHeight: Spacing.rowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(Typography.caption)
            .foregroundStyle(Palette.textTertiary)
    }

    /// One field's validation message, or nothing. Always the same helper so every error
    /// sits in the same place, at the same size, in the same colour.
    @ViewBuilder
    private func fieldError(_ message: String?) -> some View {
        if let message {
            Text(message)
                .font(Typography.caption)
                .foregroundStyle(Palette.negative)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(height: Spacing.hairlineWidth)
    }
}

#Preview {
    NavigationStack {
        RecurringEditorView(environment: PreviewSupport.environment)
    }
    .modelContainer(PreviewSupport.container)
    .environment(PreviewSupport.environment)
    .preferredColorScheme(.dark)
}
