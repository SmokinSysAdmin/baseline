import SwiftUI

/// The entry form: an amount-first sheet for creating or editing one transaction.
///
/// ## Why the amount comes first and everything else after
/// The amount is the only field a person always knows the moment they open this
/// screen, and it is the only one that needs a full-width control. So it sits at
/// the top at display size, with the number pad already open for a new entry, and
/// the choices that can be made in any order — direction, category, account, date,
/// labels — sit below. Someone recording a coffee can type the amount and hit Save
/// without ever scrolling.
///
/// ## Why the view model is built in `init`
/// ``TransactionEditorViewModel`` needs the service and both repositories, which
/// live on `AppEnvironment`. A `@State` property initializer cannot read the
/// environment, so the caller — which already has it — passes it in and the view
/// seeds its `@State` with `State(initialValue:)`. SwiftUI may re-create this
/// struct many times; only the first value is kept, so the draft is never reset by
/// a redraw.
///
/// ## Why Cancel needs no confirmation
/// Nothing is written until Save: the draft lives in the view model and the
/// service is never called. Dismissing discards it, which is what cancelling a
/// sheet already means everywhere else in iOS.
struct TransactionEditorView: View {

    @Environment(\.dismiss) private var dismiss

    @Environment(TourController.self) private var tour: TourController?

    @State private var viewModel: TransactionEditorViewModel
    @State private var isPresentingCategoryPicker = false
    @State private var isPresentingAccountPicker = false

    /// - Parameters:
    ///   - environment: The app's assembled dependencies.
    ///   - existing: The entry to edit, or `nil` to create a new one.
    init(environment: AppEnvironment, existing: TransactionSnapshot? = nil) {
        _viewModel = State(
            initialValue: TransactionEditorViewModel(
                existing: existing,
                transactionService: environment.transactionService,
                accounts: environment.accounts,
                categories: environment.categories,
                calendar: environment.calendar
            )
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if tour?.phase == .editing {
                        ErrorBanner(
                            message: "Type the amount, choose spending or income, pick an account and a category, then tap Save. If this is just a test, you can delete it at the end of the tour.",
                            tone: .info
                        )
                    }

                    if let errorMessage = viewModel.errorMessage {
                        ErrorBanner(message: errorMessage) {
                            viewModel.dismissError()
                        }
                    }

                    amountCard
                    directionSelector
                    if viewModel.kind.isTransfer {
                        transferDirectionSelector
                    }
                    detailsCard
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
                    Button("Save") { attemptSave() }
                        .disabled(!viewModel.canSave || viewModel.isSaving)
                }
            }
            .sheet(isPresented: $isPresentingCategoryPicker) {
                CategoryPickerView(
                    categories: viewModel.selectableCategories,
                    selectedID: viewModel.draft.categoryID
                ) { categoryID in
                    viewModel.select(categoryID: categoryID)
                }
            }
            .sheet(isPresented: $isPresentingAccountPicker) {
                AccountPickerView(
                    accounts: viewModel.selectableAccounts,
                    selectedID: viewModel.draft.accountID
                ) { accountID in
                    viewModel.select(accountID: accountID)
                }
            }
            .task {
                viewModel.loadReferenceData()
            }
        }
    }

    // MARK: - Amount

    private var amountCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(viewModel.kind.sign < 0 ? "Money out" : "Money in")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)

                AmountField(
                    text: $viewModel.amountText,
                    currencyCode: viewModel.currencyCode,
                    accessibilityLabel: viewModel.kind.sign < 0 ? "Amount out" : "Amount in",
                    size: .display,
                    tint: LedgerStyle.tone(for: viewModel.kind).color,
                    focusOnAppear: !viewModel.isEditingExistingEntry
                )

                fieldError(viewModel.amountErrorMessage)
            }
        }
    }

    // MARK: - Direction

    private var directionSelector: some View {
        ScopeSelector(titles: ["Expense", "Income", "Transfer"], selectedIndex: kindIndex)
    }

    /// A transfer moves money between two of the household's own accounts, so
    /// it needs a direction relative to the account chosen below, not a category.
    private var transferDirectionSelector: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ScopeSelector(titles: ["Out of this account", "Into this account"], selectedIndex: transferIndex)
            Text("A transfer moves money between your own accounts, like paying a credit card. It is not spending or income, so it has no category.")
                .font(Typography.caption)
                .foregroundStyle(Palette.textTertiary)
        }
    }

    private var transferIndex: Binding<Int> {
        Binding(
            get: { viewModel.kind == .transferIn ? 1 : 0 },
            set: { viewModel.kind = $0 == 1 ? .transferIn : .transferOut }
        )
    }

    /// `ScopeSelector` is index-based so the design system never has to know what
    /// a `TransactionKind` is; the translation lives here. Writing through the
    /// view model's `kind` setter — not `draft.kind` — is what keeps the
    /// now-disallowed category from surviving a flip.
    private var kindIndex: Binding<Int> {
        Binding(
            get: {
                switch viewModel.kind {
                case .expense: return 0
                case .income: return 1
                case .transferIn, .transferOut: return 2
                }
            },
            set: { index in
                switch index {
                case 0: viewModel.kind = .expense
                case 1: viewModel.kind = .income
                default: if !viewModel.kind.isTransfer { viewModel.kind = .transferOut }
                }
            }
        )
    }

    // MARK: - Details

    private var detailsCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if !viewModel.kind.isTransfer {
                    categoryRow
                    divider
                }
                accountRow
                divider
                dateRow
                divider
                labelField(title: "Payee", prompt: "Who was paid", text: $viewModel.payee)
                divider
                labelField(title: "Note", prompt: "What it was for", text: $viewModel.note)
            }
        }
    }

    private var dateRow: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            DatePicker(selection: $viewModel.date, displayedComponents: [.date]) {
                Text("Date")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textSecondary)
            }
            .datePickerStyle(.compact)
            .tint(Palette.brand)

            fieldError(viewModel.dateErrorMessage)
        }
    }

    private var categoryRow: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            choiceRow(
                title: "Category",
                value: viewModel.selectedCategory?.name,
                symbolName: viewModel.selectedCategory?.symbolName,
                tint: LedgerStyle.tint(forHex: viewModel.selectedCategory?.colorHex ?? "")
            ) {
                isPresentingCategoryPicker = true
            }
            fieldError(viewModel.categoryErrorMessage)
        }
    }

    private var accountRow: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            choiceRow(
                title: "Account",
                value: viewModel.selectedAccount?.name,
                symbolName: viewModel.selectedAccount?.symbolName,
                tint: LedgerStyle.tint(forHex: viewModel.selectedAccount?.colorHex ?? "")
            ) {
                isPresentingAccountPicker = true
            }
            fieldError(viewModel.accountErrorMessage)
        }
    }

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

    private func labelField(title: String, prompt: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            TextField(prompt, text: text)
                .font(Typography.body)
                .foregroundStyle(Palette.textPrimary)
                .textFieldStyle(.plain)
                // Off for both fields: a payee is a proper noun the keyboard
                // guesses badly, and autocorrecting a note the user typed
                // deliberately is worse than leaving a typo in it.
                .autocorrectionDisabled()
        }
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(height: Spacing.hairlineWidth)
    }

    /// One field's validation message, or nothing. Always rendered through the
    /// same helper so every field's error sits in the same place, at the same
    /// size, in the same colour.
    @ViewBuilder
    private func fieldError(_ message: String?) -> some View {
        if let message {
            Text(message)
                .font(Typography.caption)
                .foregroundStyle(Palette.negative)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Actions

    /// Saves and closes, or stays open with the reason on the banner.
    private func attemptSave() {
        Task {
            if await viewModel.save() {
                dismiss()
            }
        }
    }
}

#Preview {
    TransactionEditorView(environment: PreviewSupport.environment)
        .environment(PreviewSupport.environment)
        .preferredColorScheme(.dark)
}
