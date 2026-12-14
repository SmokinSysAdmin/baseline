import Foundation
import Observation

/// One `CategoryKind`'s categories, ready for a list section.
///
/// Named `CategoryKindGroup` rather than anything ending in `Section` —
/// `Section` is banned project-wide because it collides with `SwiftUI.Section`.
struct CategoryKindGroup: Identifiable, Equatable {

    /// Expense, income, or usable for both.
    let kind: CategoryKind

    /// The categories of that kind, in the user's sort order.
    let categories: [CategorySnapshot]

    /// The kind's raw value is a stable identity: a kind appears at most once.
    var id: String { kind.rawValue }

    /// What the list header says. Plain nouns rather than
    /// `CategoryKind.displayName`'s single words, because a section heading
    /// reading "Both" over a list of categories says nothing about what it means.
    var title: String {
        switch kind {
        case .expense: return "Money out"
        case .income: return "Money in"
        case .both: return "Either direction"
        }
    }
}

/// The categories screen's state: the rows grouped by kind, the counts the delete
/// sheet needs, and the outcome of the last archive or delete.
///
/// Like ``AccountListViewModel``, it derives rather than fetches — the rows arrive
/// from the ledger store so that every write updates the screen without a
/// refresh call. See `TransactionListView` for the full argument.
@Observable
@MainActor
final class CategoryListViewModel {

    /// Every category, archived ones included, in the user's sort order.
    private(set) var categories: [CategorySnapshot] = []

    /// The ledger, used only to count how many entries each category labels.
    private(set) var transactions: [TransactionSnapshot] = []

    /// Text for an ``ErrorBanner``, or `nil`.
    ///
    /// This is where `CategoryService`'s refusal to delete a system category
    /// surfaces if one ever reaches the service — the list does not offer the
    /// action, but the service is the authority and its sentence is already
    /// written for a person.
    private(set) var errorMessage: String?

    /// Whether the archived group is expanded. Collapsed by default.
    var isShowingArchived = false

    init() {}

    // MARK: - Derived state

    /// The unarchived categories, grouped by kind in a fixed order: what money
    /// goes out on, then what comes in, then the handful that work either way.
    ///
    /// Empty groups are dropped, so a user with no income categories does not get
    /// a heading over nothing.
    var groups: [CategoryKindGroup] {
        let order: [CategoryKind] = [.expense, .income, .both]
        return order.compactMap { kind -> CategoryKindGroup? in
            let matches = categories.filter { !$0.isArchived && $0.kind == kind }
            guard !matches.isEmpty else { return nil }
            return CategoryKindGroup(kind: kind, categories: matches)
        }
    }

    /// The categories the user has hidden. Their past entries keep these labels,
    /// which is why they are listed at all rather than simply gone.
    var archivedCategories: [CategorySnapshot] {
        categories.filter { $0.isArchived }
    }

    /// `true` when there are no categories at all. In practice the seeder means
    /// this is only ever true in a preview or a reset store.
    var hasNoCategories: Bool { categories.isEmpty }

    /// How many entries carry this category's label.
    func transactionCount(for id: UUID) -> Int {
        transactions.filter { $0.categoryID == id }.count
    }

    /// The categories a delete could move entries *to*.
    ///
    /// Everything except the one being deleted, archived ones included: an
    /// archived category is hidden from pickers for *new* entries but is still a
    /// valid home for history, and excluding them could leave a user with no
    /// destination at all. `CategoryService` refuses a reassignment to the
    /// category being deleted, so that one is filtered out here rather than
    /// offered and then rejected.
    func reassignmentTargets(excluding id: UUID) -> [CategorySnapshot] {
        categories.filter { $0.id != id }
    }

    /// The seeded system category — "Uncategorized" — which is the default
    /// destination for a delete.
    ///
    /// Found by scanning `isSystem` rather than by name or by a query, for the
    /// reason `CategoryRepository` documents: there is no `isSystem` predicate and
    /// this layer adds none. `nil` means the store predates the seeder, and
    /// `CategoryService.delete(_:reassigningTo:)` handles that case itself.
    var systemFallbackCategory: CategorySnapshot? {
        categories.first { $0.isSystem }
    }

    // MARK: - Input

    /// Replaces the rows and the ledger the counts are taken from. Idempotent, so
    /// it is safe to call on every body pass.
    func replaceSnapshots(categories: [CategorySnapshot], transactions: [TransactionSnapshot]) {
        self.categories = categories
        self.transactions = transactions
    }

    // MARK: - Actions

    /// Hides the category from pickers while leaving past entries labelled.
    ///
    /// Offered for system categories too: a built-in category cannot be deleted,
    /// but a user who never wants to see "Uncategorized" in a picker is entitled
    /// to hide it, and the service allows exactly that.
    func archive(_ id: UUID, using service: CategoryService) async {
        await perform(fallback: "Couldn't hide that category. Please try again.") {
            try await service.archive(id)
        }
    }

    func unarchive(_ id: UUID, using service: CategoryService) async {
        await perform(fallback: "Couldn't restore that category. Please try again.") {
            try await service.unarchive(id)
        }
    }

    /// Permanently removes the category, moving everything that referenced it to
    /// `destinationID` — or to the seeded system category when that is `nil`.
    func delete(_ id: UUID, reassigningTo destinationID: UUID?, using service: CategoryService) async {
        await perform(fallback: "Couldn't delete that category. Please try again.") {
            try await service.delete(id, reassigningTo: destinationID)
        }
    }

    func dismissError() { errorMessage = nil }

    // MARK: - Private

    private func perform(fallback: String, _ work: () async throws -> Void) async {
        do {
            try await work()
            errorMessage = nil
        } catch {
            if let serviceError = error as? ServiceError {
                errorMessage = serviceError.message
            } else {
                errorMessage = fallback
            }
        }
    }
}
