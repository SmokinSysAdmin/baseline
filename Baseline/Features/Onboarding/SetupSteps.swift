import SwiftUI

// The four steps of first-run setup. Each edits ``FirstRunSetupModel`` and
// nothing else; saving happens once, at the end.

// MARK: - Currency

struct SetupCurrencyStep: View {

    @Bindable var model: FirstRunSetupModel
    @State private var search = ""

    private static let codes: [String] = Locale.commonISOCurrencyCodes
        .filter(ValidationRules.isValidCurrencyCode)
        .sorted()

    private var matches: [String] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return Self.codes }
        return Self.codes.filter { code in
            code.lowercased().contains(query) || Self.name(for: code).lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            explanation("Pick the currency you use most. New accounts start in it, and each account can still have its own. Baseline never converts between currencies.")

            TextField("Search, e.g. CAD or euro", text: $search)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()

            LazyVStack(spacing: 0) {
                ForEach(matches, id: \.self) { code in
                    Button {
                        model.currency = code
                    } label: {
                        HStack {
                            Text(code)
                                .font(Typography.label)
                                .foregroundStyle(Palette.textPrimary)
                                .frame(width: 48, alignment: .leading)
                            Text(Self.name(for: code))
                                .font(Typography.body)
                                .foregroundStyle(Palette.textSecondary)
                            Spacer()
                            if code == model.currency {
                                Image(systemName: IconCatalog.resolved("checkmark"))
                                    .foregroundStyle(Palette.brand)
                            }
                        }
                        .frame(minHeight: Spacing.rowMinHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(code == model.currency ? .isSelected : [])
                    Divider()
                }
            }
        }
    }

    static func name(for code: String) -> String {
        Locale.current.localizedString(forCurrencyCode: code) ?? code
    }
}

// MARK: - Accounts

struct SetupAccountsStep: View {

    @Bindable var model: FirstRunSetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            explanation("Add the places your money is: a wallet, a bank account, a credit card. Enter what each holds today, so your balances start right.")

            ForEach($model.accounts) { $account in
                SurfaceCard {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        HStack {
                            TextField("Account name", text: $account.name)
                                .font(Typography.label)
                                .textFieldStyle(.roundedBorder)
                            if model.accounts.count > 1 {
                                Button {
                                    model.removeAccount(account.id)
                                } label: {
                                    Image(systemName: IconCatalog.resolved("xmark"))
                                }
                                .accessibilityLabel("Remove \(account.name)")
                            }
                        }

                        Picker("Type", selection: $account.kind) {
                            Text("Cash or bank").tag(AccountKind.cash)
                            Text("Card").tag(AccountKind.card)
                        }
                        .pickerStyle(.segmented)

                        AmountField(
                            text: $account.balance.text,
                            currencyCode: account.currencyCode,
                            accessibilityLabel: "Opening balance"
                        )

                        Toggle(account.kind == .card ? "I owe this on the card" : "This account is overdrawn",
                               isOn: $account.isOwed)
                            .font(Typography.body)

                        if let error = model.accountErrors[account.id] {
                            Text(error)
                                .font(Typography.caption)
                                .foregroundStyle(Palette.negative)
                        }
                    }
                }
            }

            Button("Add another account") { model.addAccount() }
                .buttonStyle(QuietButtonStyle())
        }
    }
}

// MARK: - Categories

struct SetupCategoriesStep: View {

    @Bindable var model: FirstRunSetupModel
    @State private var isAdding = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            explanation("These are suggestions. Switch off any you won't use and add your own. \u{201C}Uncategorized\u{201D} is always there: it catches entries from categories you delete later.")

            ForEach(model.errorsForDisplay, id: \.self) { error in
                Text(error)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.negative)
            }

            group(title: "Spending", kind: .expense)
            group(title: "Income", kind: .income)
            group(title: "Both", kind: .both)

            Button("Add a category") { isAdding = true }
                .buttonStyle(QuietButtonStyle())
        }
        .sheet(isPresented: $isAdding) {
            SetupNewCategorySheet { name, kind, symbol, color in
                model.addCategory(name: name, kind: kind, symbolName: symbol, colorHex: color)
            }
        }
    }

    @ViewBuilder
    private func group(title: String, kind: CategoryKind) -> some View {
        let indices = model.categories.indices.filter { model.categories[$0].draft.kind == kind }
        if !indices.isEmpty {
            SectionHeader(title: title)
            SurfaceCard {
                VStack(spacing: 0) {
                    ForEach(indices, id: \.self) { index in
                        row(index)
                        if index != indices.last { Divider() }
                    }
                }
            }
        }
    }

    private func row(_ index: Int) -> some View {
        let category = model.categories[index]
        return HStack(spacing: Spacing.m) {
            SymbolBadge(symbolName: category.draft.symbolName, size: .small)
            Text(category.draft.name)
                .font(Typography.body)
                .foregroundStyle(Palette.textPrimary)
            Spacer()
            if category.isCustom {
                Button {
                    model.removeCustomCategory(category.id)
                } label: {
                    Image(systemName: IconCatalog.resolved("xmark"))
                }
                .accessibilityLabel("Remove \(category.draft.name)")
            } else {
                Toggle(category.draft.name, isOn: $model.categories[index].isIncluded)
                    .labelsHidden()
            }
        }
        .frame(minHeight: Spacing.rowMinHeight)
    }
}

extension FirstRunSetupModel {
    /// Category problems, deduplicated for display above the list.
    var errorsForDisplay: [String] { Array(Set(categoryErrors)).sorted() }
}

/// A small form for a category the user wants that the suggestions lack.
struct SetupNewCategorySheet: View {

    let onAdd: (String, CategoryKind, String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind: CategoryKind = .expense
    @State private var symbolName = "tag.fill"
    @State private var colorHex = ColorPickerGrid.defaultSwatchHex

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    TextField("Name", text: $name)
                        .textFieldStyle(.roundedBorder)
                    Picker("Used for", selection: $kind) {
                        Text("Spending").tag(CategoryKind.expense)
                        Text("Income").tag(CategoryKind.income)
                        Text("Both").tag(CategoryKind.both)
                    }
                    .pickerStyle(.segmented)
                    ColorPickerGrid(selectionHex: $colorHex)
                    SymbolPickerView(
                        title: "Icon",
                        groups: IconCatalog.categoryGroups,
                        selectedSymbolName: symbolName,
                        onSelect: { symbolName = $0 }
                    )
                }
                .padding(Spacing.screenMargin)
            }
            .background(Palette.canvas)
            .navigationTitle("New category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onAdd(name, kind, symbolName, colorHex)
                        dismiss()
                    }
                    .disabled(!ValidationRules.nameErrors(for: name).isEmpty)
                }
            }
        }
    }
}

// MARK: - Summary

// MARK: - Envelopes

/// What's in each spending category's envelope today, like the website's
/// setup step. Every box may be left empty.
struct SetupEnvelopesStep: View {

    @Bindable var model: FirstRunSetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            explanation("Type what's set aside for each spending category right now. Spending from tomorrow on comes out of it. Leave one empty to fill it later on the Envelopes tab.")

            if model.envelopeCategories.isEmpty {
                explanation("You haven't picked any spending categories, so there are no envelopes to fill.")
            } else {
                SurfaceCard {
                    VStack(spacing: Spacing.s) {
                        ForEach(model.envelopeCategories) { category in
                            HStack(spacing: Spacing.m) {
                                SymbolBadge(symbolName: category.draft.symbolName,
                                            tint: LedgerStyle.tint(forHex: category.draft.colorHex), size: .small)
                                Text(category.draft.name)
                                    .font(Typography.label)
                                    .lineLimit(1)
                                Spacer(minLength: Spacing.s)
                                AmountField(text: amount(for: category.id), currencyCode: model.currency,
                                            accessibilityLabel: "\(category.draft.name) envelope amount")
                                    .frame(maxWidth: 160)
                            }
                        }
                    }
                }
            }
        }
    }

    private func amount(for id: SetupCategory.ID) -> Binding<String> {
        Binding(
            get: { model.envelopeAmounts[id]?.text ?? "" },
            set: { value in
                var field = model.envelopeAmounts[id] ?? MoneyFieldText()
                field.text = value
                model.envelopeAmounts[id] = field
            }
        )
    }
}

struct SetupSummaryStep: View {

    let model: FirstRunSetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            explanation("Here's how your household will start. Everything can be changed later in Settings.")

            SurfaceCard {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    summaryLine("Currency", "\(model.currency) \u{2013} \(SetupCurrencyStep.name(for: model.currency))")
                    Divider()
                    ForEach(model.accounts) { account in
                        summaryLine(account.draft.name, AccountBalanceStyle.text(
                            account.draft.openingBalance, currencyCode: account.currencyCode
                        ))
                    }
                    Divider()
                    summaryLine("Categories", "\(model.includedCategories.count + 1), including Uncategorized")
                    if model.filledEnvelopeCount > 0 {
                        summaryLine("Envelopes filled", "\(model.filledEnvelopeCount)")
                    }
                }
            }
        }
    }

    private func summaryLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Typography.label)
                .foregroundStyle(Palette.textPrimary)
            Spacer()
            Text(value)
                .font(Typography.body)
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shared

private func explanation(_ text: String) -> some View {
    Text(text)
        .font(Typography.body)
        .foregroundStyle(Palette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
}
