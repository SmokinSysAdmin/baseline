import SwiftUI

/// One entry, read-only, with the two actions that change it: Edit and Delete.
///
/// ## Why it resolves an id instead of receiving a snapshot
/// `LedgerRoute.transactionDetail` carries a `UUID` and nothing else — see
/// `AppRoutes.swift` for why a route never carries a model object. A navigation
/// path outlives the screen that pushed it, so by the time this view is built the
/// row may already be gone: deleted here, deleted on another screen, or removed by
/// a future sync. Resolving the id through ``TransactionRepository`` on appearance
/// makes that an ordinary state with a sentence explaining it, instead of a stale
/// reference and a crash.
///
/// The same state is reused after a successful delete, which is why deleting does
/// not pop the stack by itself: the user sees that the entry is gone and leaves
/// when they are ready.
struct TransactionDetailView: View {

    private let transactionID: UUID

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(\.dismiss) private var dismiss

    /// The resolved entry, or `nil` before the first load and after a delete.
    @State private var snapshot: TransactionSnapshot?

    /// Set once a load (or a delete) has established that there is nothing to
    /// show. Separate from `snapshot == nil` so the first frame renders as
    /// "loading" rather than flashing the deleted state.
    @State private var isResolved = false

    @State private var errorMessage: String?
    @State private var isConfirmingDelete = false

    /// Non-`nil` while the editor sheet is up. Driving the sheet from the value
    /// rather than from a `Bool` means the editor can never be presented without
    /// the entry it is supposed to edit.
    @State private var editingSnapshot: TransactionSnapshot?

    init(transactionID: UUID) {
        self.transactionID = transactionID
    }

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            content
        }
        .navigationTitle("Entry")
        // Re-resolved whenever the ledger changes: after an edit here, and when
        // another family member changes or deletes this entry.
        .onChange(of: appEnvironment.ledger.transactions, initial: true) { load() }
        .sheet(item: $editingSnapshot) { editing in
            TransactionEditorView(environment: appEnvironment, existing: editing)
        }
        .confirmationDialog(
            "Delete this entry?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { Task { await delete() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("It will be removed from every total and report. This can't be undone.")
        }
    }

    // MARK: - Content

    private var content: some View {
        VStack(spacing: 0) {
            // Above both branches, not inside the summary: a load that *failed*
            // has no summary to hang a banner on, and that is precisely the case
            // where the user most needs to be told what happened.
            if let errorMessage {
                ErrorBanner(message: errorMessage) {
                    self.errorMessage = nil
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.top, Spacing.s)
            }

            resolvedContent
        }
    }

    @ViewBuilder
    private var resolvedContent: some View {
        if let snapshot {
            summary(for: snapshot)
        } else if isResolved {
            EmptyStateView(
                symbolName: "tray",
                title: "This entry isn't here",
                message: errorMessage == nil
                    ? "It was deleted, so there's nothing left to show."
                    : "It couldn't be loaded just now. Go back and try opening it again.",
                actionTitle: "Back to the ledger"
            ) {
                dismiss()
            }
            .frame(maxHeight: .infinity)
        } else {
            ProgressView()
                .tint(Palette.brand)
                .frame(maxHeight: .infinity)
        }
    }

    private func summary(for snapshot: TransactionSnapshot) -> some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                headlineCard(for: snapshot)
                factsCard(for: snapshot)
                actions(for: snapshot)
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.l)
        }
    }

    private func headlineCard(for snapshot: TransactionSnapshot) -> some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.m) {
                    SymbolBadge(
                        symbolName: snapshot.categorySymbolName,
                        tint: LedgerStyle.tint(forHex: snapshot.categoryColorHex),
                        size: .large
                    )

                    VStack(alignment: .leading, spacing: Spacing.hair) {
                        Text(snapshot.payee.isEmpty ? snapshot.categoryName : snapshot.payee)
                            .font(Typography.titleL)
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(2)

                        Text(snapshot.kind.displayName)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.textTertiary)
                    }
                }

                ShieldedAmountLabel(
                    text: LedgerStyle.amountText(
                        snapshot.amount,
                        kind: snapshot.kind,
                        currencyCode: snapshot.currencyCode
                    ),
                    isShielded: appEnvironment.balancesHidden,
                    tone: LedgerStyle.tone(for: snapshot.kind),
                    emphasis: .display
                )
            }
        }
    }

    private func factsCard(for snapshot: TransactionSnapshot) -> some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.m) {
                fact("Date", snapshot.date.formatted(date: .long, time: .omitted))
                fact("Category", snapshot.categoryName)
                fact("Account", snapshot.accountName)
                if !snapshot.note.isEmpty {
                    fact("Note", snapshot.note)
                }
                if snapshot.originRuleID != nil {
                    // Worth saying out loud: someone looking at an entry they do
                    // not remember making should be told the app made it.
                    fact("Source", "Added by a recurring rule")
                }
            }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text(label)
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            Spacer(minLength: Spacing.s)

            Text(value)
                .font(Typography.body)
                .foregroundStyle(Palette.textPrimary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func actions(for snapshot: TransactionSnapshot) -> some View {
        VStack(spacing: Spacing.m) {
            Button("Edit entry") { editingSnapshot = snapshot }
                .buttonStyle(PrimaryButtonStyle())

            Button("Delete entry") { isConfirmingDelete = true }
                .buttonStyle(QuietButtonStyle(destructive: true))
        }
    }

    // MARK: - Data

    /// Re-resolves the entry from the ledger store.
    private func load() {
        do {
            snapshot = try appEnvironment.transactions.byID(transactionID)
            errorMessage = nil
        } catch {
            snapshot = nil
            report(error, fallback: "Couldn't load this entry. Please try again.")
        }
        isResolved = true
    }

    private func delete() async {
        do {
            try await appEnvironment.transactionService.delete(transactionID)
            snapshot = nil
            errorMessage = nil
        } catch {
            report(error, fallback: "Couldn't delete this entry. Please try again.")
        }
    }

    private func report(_ error: Error, fallback: String) {
        if let serviceError = error as? ServiceError {
            errorMessage = serviceError.message
        } else {
            errorMessage = fallback
        }
    }
}

#Preview {
    NavigationStack {
        TransactionDetailView(transactionID: PreviewSupport.sampleTransactionID)
    }
    .environment(PreviewSupport.environment)
    .preferredColorScheme(.dark)
}

#Preview("Deleted entry") {
    NavigationStack { TransactionDetailView(transactionID: UUID()) }
        .environment(PreviewSupport.environment)
        .preferredColorScheme(.dark)
}
