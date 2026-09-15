import SwiftData
import SwiftUI

/// Which sheet the categories screen currently has up. One enum driving one
/// `.sheet(item:)`, for the reason given in `AccountListView`: stacked sheet
/// modifiers on a single view are unreliable, and an enum makes the contradictory
/// states unrepresentable.
private enum CategorySheetRoute: Identifiable {
    case newCategory
    case edit(CategorySnapshot)
    case confirmDelete(CategorySnapshot)

    var id: String {
        switch self {
        case .newCategory: return "new"
        case .edit(let category): return "edit-\(category.id.uuidString)"
        case .confirmDelete(let category): return "delete-\(category.id.uuidString)"
        }
    }
}

/// Every category, grouped by what it may label.
///
/// ## Grouped by kind, because that is the rule that bites
/// A category declares which directions it may tag (`CategoryKind.allows(_:)`),
/// and the editor's category picker is filtered by it. A user who cannot find
/// "Salary" while entering an expense is looking at the consequence of that rule,
/// so this screen shows it as the structure of the list rather than as a field
/// buried in each row.
///
/// ## System categories are marked and cannot be deleted
/// Exactly one seeded category has `isSystem == true` — "Uncategorized" — and it
/// is what `CategoryService.delete(_:reassigningTo:)` reassigns orphaned entries
/// *to*. Deleting it would remove the app's only safe destination, so the service
/// refuses; this screen does not offer the action in the first place, and says why
/// on the row instead of letting the user discover it through an error.
struct CategoryListView: View {

    @Environment(AppEnvironment.self) private var appEnvironment

    @Query(sort: \CategoryRecord.sortIndex, order: .forward)
    private var categoryRecords: [CategoryRecord]

    /// Only for counting entries per category — the delete sheet states that
    /// number, and a consequence the user cannot see is not one they agreed to.
    @Query(sort: \TransactionRecord.date, order: .reverse)
    private var transactionRecords: [TransactionRecord]

    @State private var viewModel = CategoryListViewModel()
    @State private var sheetRoute: CategorySheetRoute?

    private var categorySnapshots: [CategorySnapshot] {
        CategoryMapper.snapshots(from: categoryRecords)
    }

    private var transactionSnapshots: [TransactionSnapshot] {
        TransactionMapper.snapshots(from: transactionRecords)
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            content
        }
        .navigationTitle("Categories")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New") { sheetRoute = .newCategory }
                    .font(Typography.label)
                    .foregroundStyle(Palette.brand)
            }
        }
        .sheet(item: $sheetRoute) { route in
            sheet(for: route)
        }
        .onChange(of: categorySnapshots, initial: true) { _, updated in
            viewModel.replaceSnapshots(categories: updated, transactions: transactionSnapshots)
        }
        .onChange(of: transactionSnapshots, initial: true) { _, updated in
            viewModel.replaceSnapshots(categories: categorySnapshots, transactions: updated)
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            if let errorMessage = viewModel.errorMessage {
                ErrorBanner(message: errorMessage) { viewModel.dismissError() }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.bottom, Spacing.s)
            }

            if viewModel.hasNoCategories {
                EmptyStateView(
                    symbolName: "tag.fill",
                    title: "No categories yet",
                    message: "Categories are the labels your entries get grouped under. Add the few you actually think in — you can always add more later.",
                    actionTitle: "Add a category"
                ) {
                    sheetRoute = .newCategory
                }
                .frame(maxHeight: .infinity)
            } else {
                categoryList
            }
        }
    }

    private var categoryList: some View {
        List {
            ForEach(viewModel.groups) { group in
                SwiftUI.Section {
                    ForEach(group.categories) { category in
                        row(for: category)
                    }
                } header: {
                    SectionHeader(title: group.title)
                        .listRowInsets(rowInsets)
                }
            }

            if !viewModel.archivedCategories.isEmpty {
                archivedGroup
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var archivedGroup: some View {
        SwiftUI.Section {
            if viewModel.isShowingArchived {
                ForEach(viewModel.archivedCategories) { category in
                    row(for: category)
                }
            }
        } header: {
            SectionHeader(
                title: "Hidden",
                subtitle: "\(viewModel.archivedCategories.count) kept so old entries stay labelled",
                trailingTitle: viewModel.isShowingArchived ? "Collapse" : "Show"
            ) {
                viewModel.isShowingArchived.toggle()
            }
            .listRowInsets(rowInsets)
        }
    }

    // MARK: - Rows

    private func row(for category: CategorySnapshot) -> some View {
        CategoryRow(
            category: category,
            entryCount: viewModel.transactionCount(for: category.id)
        ) {
            sheetRoute = .edit(category)
        }
        .listRowInsets(rowInsets)
        .listRowBackground(Palette.canvas)
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if category.isArchived {
                Button("Restore") {
                    viewModel.unarchive(category.id, using: appEnvironment.categoryService)
                }
                .tint(Palette.brand)
            } else {
                Button("Archive") {
                    viewModel.archive(category.id, using: appEnvironment.categoryService)
                }
                .tint(Palette.brand)
            }

            // Not offered for a built-in category: the service refuses it, and an
            // action that always fails is worse than no action.
            if !category.isSystem {
                Button("Delete", role: .destructive) {
                    sheetRoute = .confirmDelete(category)
                }
            }
        }
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(
            top: Spacing.xs,
            leading: Spacing.screenMargin,
            bottom: Spacing.xs,
            trailing: Spacing.screenMargin
        )
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheet(for route: CategorySheetRoute) -> some View {
        switch route {
        case .newCategory:
            CategoryEditorView(environment: appEnvironment)

        case .edit(let category):
            CategoryEditorView(environment: appEnvironment, existing: category)

        case .confirmDelete(let category):
            CategoryDeleteSheet(
                category: category,
                affectedTransactionCount: viewModel.transactionCount(for: category.id),
                reassignmentTargets: viewModel.reassignmentTargets(excluding: category.id),
                defaultTargetID: viewModel.systemFallbackCategory?.id,
                onArchiveInstead: {
                    viewModel.archive(category.id, using: appEnvironment.categoryService)
                },
                onDelete: { destinationID in
                    viewModel.delete(
                        category.id,
                        reassigningTo: destinationID,
                        using: appEnvironment.categoryService
                    )
                }
            )
        }
    }
}

/// One category row: icon, name, how many entries carry it, and whether it is
/// built in.
///
/// A `Button` rather than a `NavigationLink`, because a category has no detail
/// screen — tapping one opens its editor, which is a modal task with a cancel.
private struct CategoryRow: View {

    let category: CategorySnapshot
    let entryCount: Int
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: Spacing.m) {
                SymbolBadge(
                    symbolName: category.symbolName,
                    tint: LedgerStyle.tint(forHex: category.colorHex)
                )

                VStack(alignment: .leading, spacing: Spacing.hair) {
                    Text(category.name)
                        .font(Typography.titleM)
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: Spacing.s)

                if category.isSystem {
                    // The visual mark for "this one is built in". It is also the
                    // explanation for why the swipe offers no Delete.
                    CategoryTag(title: "Built in", tint: Palette.textTertiary)
                }
            }
            .padding(.vertical, Spacing.xs)
            .frame(minHeight: Spacing.rowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts = [entryCount == 1 ? "1 entry" : "\(entryCount) entries"]
        if category.isArchived {
            parts.append("Hidden")
        }
        return parts.joined(separator: " · ")
    }
}

#Preview {
    NavigationStack { CategoryListView() }
        .modelContainer(PreviewSupport.container)
        .environment(PreviewSupport.environment)
        .preferredColorScheme(.dark)
}
