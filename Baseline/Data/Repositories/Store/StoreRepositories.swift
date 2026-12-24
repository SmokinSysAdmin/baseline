import Foundation

// The repositories answer from ``LedgerStore``'s in-memory lists, which
// PowerSync keeps current. Reads never touch the database, so they cannot fail
// and are cheap enough to call from a view body.

@MainActor
struct StoreAccountRepository: AccountRepository {
    let store: LedgerStore

    func all() throws -> [AccountSnapshot] { store.accounts }
    func unarchived() throws -> [AccountSnapshot] { store.accounts.filter { !$0.isArchived } }
    func byID(_ id: UUID) throws -> AccountSnapshot? { store.accounts.first { $0.id == id } }
}

@MainActor
struct StoreCategoryRepository: CategoryRepository {
    let store: LedgerStore

    func all() throws -> [CategorySnapshot] { store.categories }
    func unarchived() throws -> [CategorySnapshot] { store.categories.filter { !$0.isArchived } }
    func byID(_ id: UUID) throws -> CategorySnapshot? { store.categories.first { $0.id == id } }
}

@MainActor
struct StoreTransactionRepository: TransactionRepository {
    let store: LedgerStore

    func all() throws -> [TransactionSnapshot] { store.transactions }
    func inRange(_ range: DateRange) throws -> [TransactionSnapshot] {
        store.transactions.filter { range.contains($0.date) }
    }
    func byID(_ id: UUID) throws -> TransactionSnapshot? { store.transactions.first { $0.id == id } }
}

@MainActor
struct StoreBudgetRepository: BudgetRepository {
    let store: LedgerStore

    func all() throws -> [BudgetSnapshot] { store.budgets }
    func active() throws -> [BudgetSnapshot] { store.budgets.filter(\.isActive) }
    func byID(_ id: UUID) throws -> BudgetSnapshot? { store.budgets.first { $0.id == id } }
}

@MainActor
struct StoreRecurringRuleRepository: RecurringRuleRepository {
    let store: LedgerStore

    func all() throws -> [RecurringRuleSnapshot] { store.recurringRules }
    func active() throws -> [RecurringRuleSnapshot] { store.recurringRules.filter(\.isActive) }
    func dueBefore(_ cutoff: Date) throws -> [RecurringRuleSnapshot] {
        store.recurringRules.filter { rule in
            rule.isActive && (store.nextDueDates[rule.id].map { $0 < cutoff } ?? false)
        }
    }
}
