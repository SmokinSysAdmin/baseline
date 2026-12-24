import SwiftUI

/// One envelope: what's in it, what changed since its starting amount, and the
/// four actions. Read live from the ledger, so it updates as money moves.
struct EnvelopeDetailView: View {

    @Environment(AppEnvironment.self) private var appEnvironment

    let categoryID: UUID

    @State private var action: EnvelopeAction?
    @State private var errorMessage: String?

    private var envelopes: [Envelope] {
        EnvelopeCalculator.envelopes(
            categories: appEnvironment.ledger.categories,
            entries: appEnvironment.ledger.envelopeEntries,
            transactions: appEnvironment.ledger.transactions,
            calendar: appEnvironment.calendar
        )
    }

    private var currencyCode: String { EnvelopeCalculator.householdCurrency(appEnvironment.ledger.accounts) }

    var body: some View {
        let all = envelopes
        Group {
            if let envelope = all.first(where: { $0.id == categoryID }) {
                content(envelope, all: all)
            } else {
                EmptyStateView(symbolName: "tray", title: "This envelope is gone",
                               message: "Its category was deleted, archived or changed to income.")
            }
        }
        .background(Palette.canvas.ignoresSafeArea())
    }

    private func content(_ envelope: Envelope, all: [Envelope]) -> some View {
        List {
            SwiftUI.Section {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    if let available = envelope.available {
                        ShieldedAmountLabel(
                            text: EnvelopeStyle.text(available, currencyCode: currencyCode),
                            isShielded: appEnvironment.balancesHidden,
                            tone: EnvelopeStyle.tone(available)
                        )
                    } else {
                        Text("No amount yet").font(Typography.titleM).foregroundStyle(Palette.textSecondary)
                    }
                    Text(EnvelopeStyle.summary(envelope, currencyCode: currencyCode, calendar: appEnvironment.calendar))
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Spacing.s)
            }

            SwiftUI.Section {
                if envelope.available == nil {
                    Button("Set amount") { action = .set }
                } else {
                    Button("Add money") { action = .add }
                    Button("Take money out") { action = .takeOut }
                    Button("Move to another envelope") { action = .move }
                        .disabled(all.count < 2)
                    Button("Set a new amount") { action = .set }
                }
            }

            if !envelope.history.isEmpty {
                SwiftUI.Section {
                    ForEach(envelope.history) { entry in
                        historyRow(entry)
                    }
                } header: {
                    Text("Since the starting amount")
                } footer: {
                    Text("Undoing a move undoes both envelopes. Undoing the starting amount goes back to the one before it.")
                }
            }

            if let errorMessage {
                SwiftUI.Section { Text(errorMessage).foregroundStyle(Palette.negative) }
            }
        }
        .navigationTitle(envelope.category.name)
        .sheet(item: $action) { action in
            EnvelopeActionSheet(action: action, envelope: envelope, envelopes: all, currencyCode: currencyCode)
        }
    }

    private func historyRow(_ entry: EnvelopeEntrySnapshot) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text(EnvelopeStyle.describe(entry, currencyCode: currencyCode, calendar: appEnvironment.calendar))
                    .font(Typography.body)
                Text([entry.occurredAt.formatted(date: .abbreviated, time: .shortened), entry.note]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
            }
            Spacer()
            Button("Undo") { undo(entry) }
                .font(Typography.label)
                .buttonStyle(.borderless)
        }
    }

    private func undo(_ entry: EnvelopeEntrySnapshot) {
        errorMessage = nil
        let service = appEnvironment.envelopeService
        Task {
            do {
                try await service.undo(entry)
            } catch {
                errorMessage = (error as? ServiceError)?.message ?? "This couldn't be undone. Try again."
            }
        }
    }
}
