import SwiftUI

/// The form for creating or editing one account.
///
/// ## Why the opening balance leads
/// It is the only field that needs a keypad, and it is the field a user is most
/// likely to get wrong: everything else is a name or a choice, but an opening
/// balance typed with the wrong sign makes every balance in the app wrong from
/// then on. So it sits at the top at display size, with the held/owed control
/// directly beneath the figure where the consequence of the choice is legible,
/// and the keypad under that.
///
/// ## Why the view model is built in `init`
/// ``AccountEditorViewModel`` needs `AccountService`, which lives on
/// `AppEnvironment`, and a `@State` property initializer cannot read the
/// environment. The caller — which already has it — passes it in and this view
/// seeds its `@State` with `State(initialValue:)`. SwiftUI may re-create this
/// struct many times; only the first value is kept, so a redraw never resets the
/// draft.
///
/// ## Why Cancel needs no confirmation
/// Nothing is written until Save: the draft lives in the view model and the
/// service is never called. Dismissing discards it, which is what cancelling a
/// sheet already means everywhere else in iOS.
struct AccountEditorView: View {

    @Environment(\.dismiss) private var dismiss

    @State private var viewModel: AccountEditorViewModel
    @State private var isPresentingSymbolPicker = false

    /// - Parameters:
    ///   - environment: The app's assembled dependencies.
    ///   - existing: The account to edit, or `nil` to create a new one.
    init(environment: AppEnvironment, existing: AccountSnapshot? = nil) {
        _viewModel = State(
            initialValue: AccountEditorViewModel(
                existing: existing,
                accountService: environment.accountService,
                defaultCurrencyCode: existing?.currencyCode ?? "USD"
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

                    openingBalanceCard
                    keypad
                    detailsCard
                    appearanceCard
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
            .sheet(isPresented: $isPresentingSymbolPicker) {
                SymbolPickerView(
                    title: "Account icon",
                    groups: IconCatalog.accountGroups,
                    selectedSymbolName: viewModel.symbolName
                ) { symbolName in
                    viewModel.symbolName = symbolName
                }
            }
        }
    }

    // MARK: - Opening balance

    private var openingBalanceCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Balance before any entries")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)

                AmountLabel(
                    text: AccountBalanceStyle.text(
                        viewModel.openingBalance,
                        currencyCode: viewModel.currencyCode
                    ),
                    tone: AccountBalanceStyle.tone(for: viewModel.openingBalance),
                    emphasis: .display
                )

                signControl
                fieldError(viewModel.openingBalanceErrorMessage)
            }
        }
    }

    /// The sign, as words rather than as a minus key.
    ///
    /// A negative opening balance is entirely legitimate — a card being tracked
    /// from its statement balance starts in debt — and nothing here blocks it.
    /// The keypad emits digits only (`MoneyInputBuffer` never parses a separator
    /// or a sign), so this control is what supplies the direction.
    private var signControl: some View {
        Toggle(isOn: $viewModel.isOpeningBalanceNegative) {
            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text("This account starts in debt")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textSecondary)
                Text("Turn this on for a card you already owe money on.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Palette.brand)
    }

    private var keypad: some View {
        AmountKeypad(
            submitTitle: "Save",
            isSubmitEnabled: viewModel.canSave,
            onDigit: { viewModel.appendDigit($0) },
            onDelete: { viewModel.deleteDigit() },
            onSubmit: { attemptSave() }
        )
    }

    // MARK: - Details

    private var detailsCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.l) {
                nameField
                divider
                kindSelector
                divider
                currencyField
            }
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Name")
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            TextField("Everyday, Visa, Rainy day…", text: $viewModel.name)
                .font(Typography.body)
                .foregroundStyle(Palette.textPrimary)
                .textFieldStyle(.plain)
                // An account name is a label the user invented; correcting it is
                // never help.
                .autocorrectionDisabled()

            fieldError(viewModel.nameErrorMessage)
        }
    }

    /// `ScopeSelector` is index-based so the design system never has to know what
    /// an `AccountKind` is; the translation lives here.
    private var kindSelector: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Kind")
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            ScopeSelector(
                titles: AccountKind.allCases.map { $0.displayName },
                selectedIndex: kindIndex
            )
        }
    }

    private var kindIndex: Binding<Int> {
        Binding(
            get: { AccountKind.allCases.firstIndex(of: viewModel.kind) ?? 0 },
            set: { index in
                guard AccountKind.allCases.indices.contains(index) else { return }
                viewModel.kind = AccountKind.allCases[index]
            }
        )
    }

    private var currencyField: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Currency")
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            TextField("USD", text: $viewModel.currencyCode)
                .font(Typography.numeric)
                .foregroundStyle(Palette.textPrimary)
                .textFieldStyle(.plain)
                // Three capitals is the only accepted spelling, and the code is
                // never a word the keyboard should guess at.
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()

            Text("Three letters, like USD or EUR. Balances in different currencies are never added together.")
                .font(Typography.caption)
                .foregroundStyle(Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            fieldError(viewModel.currencyErrorMessage)
        }
    }

    // MARK: - Appearance

    private var appearanceCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.l) {
                iconRow
                fieldError(viewModel.symbolErrorMessage)
                divider
                ColorPickerGrid(selectionHex: $viewModel.colorHex)
                fieldError(viewModel.colorErrorMessage)
            }
        }
    }

    private var iconRow: some View {
        Button {
            isPresentingSymbolPicker = true
        } label: {
            HStack(spacing: Spacing.m) {
                SymbolBadge(
                    symbolName: viewModel.symbolName,
                    tint: LedgerStyle.tint(forHex: viewModel.colorHex)
                )

                Text("Icon")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textSecondary)

                Spacer(minLength: Spacing.s)

                Text(IconCatalog.displayName(for: viewModel.symbolName) ?? "Choose")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textPrimary)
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

    // MARK: - Shared pieces

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(height: Spacing.hairlineWidth)
    }

    /// One field's validation message, or nothing. Always through the same helper
    /// so every error sits in the same place, at the same size, in the same
    /// colour.
    @ViewBuilder
    private func fieldError(_ message: String?) -> some View {
        if let message {
            Text(message)
                .font(Typography.caption)
                .foregroundStyle(Palette.negative)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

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
    AccountEditorView(environment: PreviewSupport.environment)
        .environment(PreviewSupport.environment)
        .preferredColorScheme(.dark)
}
