import SwiftUI

/// The one way to type an amount anywhere in the app.
///
/// The system decimal keypad, the currency code beside the figure, and text read
/// by ``MoneyFieldText``: `755` is 755.00 and `7.55` is 7.55. New entries,
/// account balances, recurring items, budget limits and first-run setup all use
/// it, so typing an amount works the same on every screen, and the same as on
/// the website.
///
/// The decimal keypad has no return key, so a Done button sits above it while
/// this field has focus. It is added only while focused: one per field would
/// stack several Done buttons on a screen with many amounts.
struct AmountField: View {

    enum Size {
        /// The amount a screen is about, at display size.
        case display
        /// An amount among other fields.
        case regular
    }

    @Binding private var text: String
    private let currencyCode: String
    private let accessibilityLabel: String
    private let size: Size
    private let tint: Color
    private let focusOnAppear: Bool

    @FocusState private var isFocused: Bool

    /// - Parameters:
    ///   - text: A ``MoneyFieldText``'s `text`, which sanitises what is typed.
    ///   - currencyCode: Shown beside the figure; the ISO code is fine.
    ///   - accessibilityLabel: What VoiceOver calls the field.
    ///   - size: `.display` for the screen's main amount.
    ///   - tint: The figure's colour, e.g. the tone for money in or out.
    ///   - focusOnAppear: Opens the keypad straight away, for a screen whose
    ///     first job is the amount.
    init(
        text: Binding<String>,
        currencyCode: String,
        accessibilityLabel: String,
        size: Size = .regular,
        tint: Color = Palette.textPrimary,
        focusOnAppear: Bool = false
    ) {
        self._text = text
        self.currencyCode = currencyCode
        self.accessibilityLabel = accessibilityLabel
        self.size = size
        self.tint = tint
        self.focusOnAppear = focusOnAppear
    }

    var body: some View {
        HStack(spacing: Spacing.s) {
            Text(currencyCode)
                .font(size == .display ? Typography.titleM : Typography.numericCaption)
                .foregroundStyle(Palette.textTertiary)

            TextField("0.00", text: $text)
                .font(size == .display ? Typography.displayAmount.monospacedDigit() : Typography.numeric)
                .foregroundStyle(tint)
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .focused($isFocused)
                .accessibilityLabel(accessibilityLabel)
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, size == .display ? Spacing.s : Spacing.xs)
        .background(Palette.surfaceSunken)
        .clipShape(RoundedRectangle(cornerRadius: Radius.tight, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.tight, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: Spacing.hairlineWidth)
        }
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
        .toolbar {
            if isFocused {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isFocused = false }
                        .font(Typography.label)
                }
            }
        }
        .onAppear {
            if focusOnAppear { isFocused = true }
        }
    }
}

#Preview {
    VStack(spacing: Spacing.m) {
        AmountField(text: .constant("755"), currencyCode: "CAD", accessibilityLabel: "Amount", size: .display)
        AmountField(text: .constant("12.50"), currencyCode: "CAD", accessibilityLabel: "Limit")
        AmountField(text: .constant(""), currencyCode: "CAD", accessibilityLabel: "Empty")
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
