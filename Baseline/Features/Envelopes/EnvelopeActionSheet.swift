import SwiftUI

/// What the sheet does to an envelope.
enum EnvelopeAction: String, Identifiable {
    case set, add, takeOut, move
    var id: String { rawValue }

    var title: String {
        switch self {
        case .set: return "Set amount"
        case .add: return "Add money"
        case .takeOut: return "Take money out"
        case .move: return "Move money"
        }
    }
}

/// Set, add to, take out of, or move money from one envelope — the same four
/// actions as the website's Envelopes page.
struct EnvelopeActionSheet: View {

    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(\.dismiss) private var dismiss

    let action: EnvelopeAction
    let envelope: Envelope
    /// Every envelope, for choosing where a move goes.
    let envelopes: [Envelope]
    let currencyCode: String

    @State private var amount = MoneyFieldText()
    @State private var overspent = false
    @State private var note = ""
    @State private var destination: UUID?
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var others: [Envelope] { envelopes.filter { $0.id != envelope.id } }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    HStack(spacing: Spacing.m) {
                        SymbolBadge(symbolName: envelope.category.symbolName, tint: EnvelopeStyle.tint(envelope.category), size: .small)
                        Text(envelope.category.name).font(Typography.titleM)
                        Spacer()
                        if let available = envelope.available {
                            Text(EnvelopeStyle.text(available, currencyCode: currencyCode))
                                .font(Typography.numeric)
                                .foregroundStyle(EnvelopeStyle.tone(available).color)
                        }
                    }
                }

                SwiftUI.Section {
                    AmountField(text: $amount.text, currencyCode: currencyCode,
                                accessibilityLabel: "Amount", focusOnAppear: true)
                    if action == .set {
                        Toggle("This envelope is overspent", isOn: $overspent)
                    }
                    if action == .move {
                        Picker("Move to", selection: $destination) {
                            Text("Choose an envelope").tag(UUID?.none)
                            ForEach(others) { other in
                                Text(other.category.name).tag(UUID?.some(other.id))
                            }
                        }
                    }
                    if action == .add || action == .takeOut {
                        TextField("Note (optional)", text: $note)
                    }
                } footer: {
                    Text(footer).font(Typography.caption)
                }

                if let errorMessage {
                    SwiftUI.Section {
                        Text(errorMessage).foregroundStyle(Palette.negative)
                    }
                }
            }
            .navigationTitle(action.title)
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
    }

    private var footer: String {
        switch action {
        case .set:
            return "What's in this envelope today. Spending dated after today comes out of it, and anything added or taken out before now stops counting."
        case .add: return "Adds this to the envelope."
        case .takeOut: return "Takes this out of the envelope."
        case .move: return "Takes this out of \(envelope.category.name) and puts it in the envelope you choose."
        }
    }

    private func save() {
        let cents = amount.money.minorUnits
        if action != .set && cents == 0 {
            errorMessage = "Enter an amount greater than zero."
            return
        }
        let target = destination
        if action == .move && target == nil {
            errorMessage = "Choose the envelope to move the money to."
            return
        }
        isSaving = true
        errorMessage = nil
        let service = appEnvironment.envelopeService
        let category = envelope.id
        let today = EnvelopeCalculator.day(Date(), calendar: appEnvironment.calendar)
        Task {
            do {
                switch action {
                case .set:
                    try await service.setAmounts([(category, overspent ? -cents : cents)], asOf: today)
                case .add:
                    try await service.adjust(category, by: cents, note: note)
                case .takeOut:
                    try await service.adjust(category, by: -cents, note: note)
                case .move:
                    guard let target else { return }
                    try await service.move(cents, from: category, to: target)
                }
                dismiss()
            } catch {
                errorMessage = (error as? ServiceError)?.message ?? "This change couldn't be saved. Try again."
                isSaving = false
            }
        }
    }
}
