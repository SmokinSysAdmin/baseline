import Foundation
import Observation

/// One account being set up: its draft plus the two controls that make up the
/// opening balance.
struct SetupAccount: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var kind: AccountKind
    var currencyCode: String
    var balance: MoneyFieldText
    /// "I owe money on this": a card usually starts negative, but the app
    /// never guesses the sign on someone's behalf.
    var isOwed: Bool

    init(name: String, kind: AccountKind, currencyCode: String) {
        self.name = name
        self.kind = kind
        self.currencyCode = currencyCode
        self.balance = MoneyFieldText()
        self.isOwed = false
    }

    var draft: AccountDraft {
        let amount = balance.money
        return AccountDraft(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind,
            openingBalance: isOwed ? Money(minorUnits: -amount.minorUnits) : amount,
            currencyCode: currencyCode,
            symbolName: kind == .card ? "creditcard.fill" : "banknote.fill",
            colorHex: kind == .card ? "#3C6296" : "#0F5257"
        )
    }
}

/// One category offered during setup, switched on unless the user turns it off.
struct SetupCategory: Identifiable, Equatable {
    let id = UUID()
    var draft: CategoryDraft
    var isIncluded = true
    /// Added by the user during setup rather than offered by the app.
    let isCustom: Bool
}

/// The state behind first-run setup: currency, accounts, then categories.
///
/// Nothing is saved until ``finish(using:)``, which hands everything to
/// ``HouseholdSetupService`` in one transaction. ``skip(using:)`` saves the
/// defaults the same way, so a skipped setup and a completed one leave the
/// household in the same shape.
@Observable
@MainActor
final class FirstRunSetupModel {

    enum Step: Int, CaseIterable {
        case currency, accounts, categories, envelopes, summary
    }

    var step: Step = .currency

    /// The household's main currency, which new accounts start in.
    var currency: String {
        didSet {
            // Accounts still in the old default follow the new one; an account
            // the user deliberately set to something else keeps it.
            for index in accounts.indices where accounts[index].currencyCode == oldValue {
                accounts[index].currencyCode = currency
            }
        }
    }

    var accounts: [SetupAccount]
    var categories: [SetupCategory]

    /// What's in each spending category's envelope today, by category. An
    /// empty field leaves that envelope to be filled in later.
    var envelopeAmounts: [SetupCategory.ID: MoneyFieldText] = [:]

    private(set) var errorMessage: String?
    private(set) var isSaving = false

    private let accountValidator = AccountDraftValidator()
    private let categoryValidator = CategoryDraftValidator()

    init(currency: String = StarterCatalog.regionCurrency) {
        self.currency = currency
        self.accounts = [SetupAccount(name: "Cash", kind: .cash, currencyCode: currency)]
        self.categories = StarterCatalog.allCategories.map { SetupCategory(draft: $0, isCustom: false) }
    }

    // MARK: - Navigation

    var canContinue: Bool {
        switch step {
        case .currency: return ValidationRules.isValidCurrencyCode(currency)
        case .accounts: return !accounts.isEmpty && accountErrors.isEmpty
        case .categories: return categoryErrors.isEmpty
        case .envelopes: return true
        case .summary: return !isSaving
        }
    }

    func next() {
        guard canContinue, let following = Step(rawValue: step.rawValue + 1) else { return }
        errorMessage = nil
        step = following
    }

    func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        errorMessage = nil
        step = previous
    }

    // MARK: - Accounts

    func addAccount() {
        accounts.append(SetupAccount(name: "", kind: .card, currencyCode: currency))
    }

    func removeAccount(_ id: SetupAccount.ID) {
        guard accounts.count > 1 else { return }
        accounts.removeAll { $0.id == id }
    }

    /// The first problem with each account, keyed by account, for the fields.
    var accountErrors: [SetupAccount.ID: String] {
        var result: [SetupAccount.ID: String] = [:]
        for account in accounts {
            if let first = accountValidator.validate(account.draft).first {
                result[account.id] = first.message
            }
        }
        return result
    }

    // MARK: - Categories

    func addCategory(name: String, kind: CategoryKind, symbolName: String, colorHex: String) {
        let next = (categories.map(\.draft.sortIndex).max() ?? 0) + 1
        let draft = CategoryDraft(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind,
            symbolName: symbolName,
            colorHex: colorHex,
            sortIndex: next
        )
        categories.append(SetupCategory(draft: draft, isCustom: true))
    }

    func removeCustomCategory(_ id: SetupCategory.ID) {
        categories.removeAll { $0.id == id && $0.isCustom }
    }

    var includedCategories: [CategoryDraft] {
        categories.filter(\.isIncluded).map(\.draft)
    }

    var categoryErrors: [String] {
        var errors = includedCategories.flatMap(categoryValidator.validate).map(\.message)
        let names = includedCategories.map { $0.name.lowercased() }
        if Set(names).count != names.count {
            errors.append("Two categories have the same name.")
        }
        if names.contains(CategoryMapper.uncategorizedName.lowercased()) {
            errors.append("\u{201C}\(CategoryMapper.uncategorizedName)\u{201D} is already included.")
        }
        return errors
    }

    // MARK: - Envelopes

    /// The chosen categories that get an envelope: spending ones, not income.
    var envelopeCategories: [SetupCategory] {
        categories.filter { $0.isIncluded && $0.draft.kind != .income }
    }

    /// How many envelopes have an amount typed in.
    var filledEnvelopeCount: Int {
        envelopeCategories.filter { !(envelopeAmounts[$0.id]?.text.isEmpty ?? true) }.count
    }

    /// The typed amounts, by lower-cased category name, for the save.
    private var startingAmounts: [String: Int] {
        var result: [String: Int] = [:]
        for category in envelopeCategories {
            guard let field = envelopeAmounts[category.id], !field.text.isEmpty else { continue }
            result[category.draft.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = field.money.minorUnits
        }
        return result
    }

    // MARK: - Saving

    /// - Parameter today: The day the envelope amounts count from, `yyyy-MM-dd`.
    func finish(using service: HouseholdSetupService, today: String? = nil) async -> Bool {
        let day = today ?? EnvelopeCalculator.day(Date(), calendar: .current)
        return await save(accounts: accounts.map(\.draft), categories: includedCategories,
                          startingAmounts: startingAmounts, asOf: day, using: service)
    }

    /// Sets the household up with the defaults: one Cash account in the
    /// phone's currency and every starter category.
    func skip(using service: HouseholdSetupService) async -> Bool {
        await save(
            accounts: [StarterCatalog.firstAccount(currency: currency)],
            categories: StarterCatalog.allCategories,
            using: service
        )
    }

    func dismissError() { errorMessage = nil }

    private func save(
        accounts: [AccountDraft], categories: [CategoryDraft],
        startingAmounts: [String: Int] = [:], asOf: String? = nil,
        using service: HouseholdSetupService
    ) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            try await service.complete(accounts: accounts, categories: categories,
                                       startingAmounts: startingAmounts, asOf: asOf)
            errorMessage = nil
            return true
        } catch let error as ServiceError {
            errorMessage = error.message
            return false
        } catch {
            errorMessage = "Couldn't save your setup. Please try again."
            return false
        }
    }
}
