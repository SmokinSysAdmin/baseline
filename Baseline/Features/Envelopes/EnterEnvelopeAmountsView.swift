import SwiftUI

/// Type what's in every envelope today, in one go, like the website's "Enter
/// amounts". Only boxes changed from what they showed when the sheet opened
/// are saved, so a balance that moved meanwhile is never overwritten.
struct EnterEnvelopeAmountsView: View {

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(\.dismiss) private var dismiss

    let envelopes: [Envelope]
    let currencyCode: String

    @State private var fields: [UUID: MoneyFieldText] = [:]
    @State private var initial: [UUID: String] = [:]
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    ForEach(envelopes) { envelope in
                        HStack(spacing: Spacing.m) {
                            SymbolBadge(symbolName: envelope.category.symbolName,
                                        tint: EnvelopeStyle.tint(envelope.category), size: .small)
                            Text(envelope.category.name)
                                .lineLimit(1)
                            Spacer(minLength: Spacing.s)
                            AmountField(text: binding(for: envelope.id), currencyCode: currencyCode,
                                        accessibilityLabel: "\(envelope.category.name) amount")
                                .frame(maxWidth: 160)
                        }
                    }
                } footer: {
                    Text("Type what's in each envelope right now. Spending dated after today comes out of these amounts. "
                         + "Leave one empty to skip it. To record an overspent envelope, open it and use Set a new amount.")
                        .font(Typography.caption)
                }

                if let errorMessage {
                    SwiftUI.Section { Text(errorMessage).foregroundStyle(Palette.negative) }
                }
            }
            .navigationTitle("Enter amounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save") { save() }
                        .disabled(isSaving)
                }
            }
        }
        .onAppear(perform: seed)
    }

    private func binding(for id: UUID) -> Binding<String> {
        Binding(
            get: { fields[id]?.text ?? "" },
            set: { value in
                var field = fields[id] ?? MoneyFieldText()
                field.text = value
                fields[id] = field
            }
        )
    }

    /// Positive balances start filled in; an empty or overspent one starts empty.
    private func seed() {
        guard initial.isEmpty else { return }
        for envelope in envelopes {
            let available = envelope.available ?? 0
            let field = MoneyFieldText(money: Money(minorUnits: max(available, 0)))
            fields[envelope.id] = field
            initial[envelope.id] = field.text
        }
    }

    private func save() {
        let changes: [(categoryID: UUID, amount: Int)] = envelopes.compactMap { envelope in
            guard let field = fields[envelope.id], !field.text.isEmpty, field.text != initial[envelope.id] else { return nil }
            return (envelope.id, field.money.minorUnits)
        }
        guard !changes.isEmpty else { return dismiss() }
        isSaving = true
        errorMessage = nil
        let service = appEnvironment.envelopeService
        let today = EnvelopeCalculator.day(Date(), calendar: appEnvironment.calendar)
        Task {
            do {
                try await service.setAmounts(changes, asOf: today)
                dismiss()
            } catch {
                errorMessage = (error as? ServiceError)?.message ?? "These amounts couldn't be saved. Try again."
                isSaving = false
            }
        }
    }
}
