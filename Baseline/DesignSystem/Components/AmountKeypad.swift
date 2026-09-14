import SwiftUI

/// A numeric keypad for entering an amount.
///
/// **Pure UI.**  It emits `onDigit`, `onDelete` and `onSubmit` and holds no
/// state of its own -- no running value, no formatting, no currency, no
/// validation.  All of that belongs to whatever owns the amount; a keypad that
/// also does arithmetic is two things that have to be tested together.
///
/// The layout is a plain `VStack` of `HStack`s rather than a grid: twelve fixed
/// keys do not need a layout engine, and the stack version has no lazy-loading
/// or sizing surprises.
///
/// Keys are large (52pt minimum) and sit on raised surfaces above a sunken
/// well, because this is the one screen in the app where the user is typing
/// rather than reading, and thumb accuracy matters more than density.
struct AmountKeypad: View {

    private let submitTitle: String
    private let isSubmitEnabled: Bool
    private let onDigit: (Int) -> Void
    private let onDelete: () -> Void
    private let onSubmit: () -> Void

    init(
        submitTitle: String = "Done",
        isSubmitEnabled: Bool = true,
        onDigit: @escaping (Int) -> Void,
        onDelete: @escaping () -> Void,
        onSubmit: @escaping () -> Void
    ) {
        self.submitTitle = submitTitle
        self.isSubmitEnabled = isSubmitEnabled
        self.onDigit = onDigit
        self.onDelete = onDelete
        self.onSubmit = onSubmit
    }

    private let rows: [[Int]] = [[1, 2, 3], [4, 5, 6], [7, 8, 9]]

    var body: some View {
        VStack(spacing: Spacing.s) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: Spacing.s) {
                    ForEach(row, id: \.self) { digit in
                        digitKey(digit)
                    }
                }
            }

            HStack(spacing: Spacing.s) {
                deleteKey
                digitKey(0)
                submitKey
            }
        }
        .padding(Spacing.s)
        .background(Palette.surfaceSunken)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    // MARK: - Keys

    private func digitKey(_ digit: Int) -> some View {
        Button {
            onDigit(digit)
        } label: {
            Text(String(digit))
                .font(Typography.titleL)
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
        }
        .buttonStyle(KeyStyle(fill: Palette.surfaceRaised))
        .accessibilityLabel(String(digit))
    }

    private var deleteKey: some View {
        Button {
            onDelete()
        } label: {
            Image(systemName: IconCatalog.resolved("delete.left"))
                .font(Typography.titleM)
                .foregroundStyle(Palette.textSecondary)
        }
        .buttonStyle(KeyStyle(fill: Palette.surface))
        .accessibilityLabel("Delete")
    }

    private var submitKey: some View {
        Button {
            onSubmit()
        } label: {
            Text(submitTitle)
                .font(Typography.label)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Palette.onAccent)
        }
        .buttonStyle(KeyStyle(fill: Palette.accent))
        .disabled(!isSubmitEnabled)
        .accessibilityLabel(submitTitle)
    }

    /// One key: equal width, `controlHeight` tall, press feedback via `Motion`.
    private struct KeyStyle: ButtonStyle {
        let fill: Color

        func makeBody(configuration: ButtonStyleConfiguration) -> some View {
            KeyLabel(configuration: configuration, fill: fill)
        }

        private struct KeyLabel: View {
            let configuration: ButtonStyleConfiguration
            let fill: Color

            @Environment(\.isEnabled) private var isEnabled

            var body: some View {
                configuration.label
                    .frame(maxWidth: .infinity, minHeight: Spacing.controlHeight)
                    .background(fill)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    .opacity(isEnabled ? 1.0 : Motion.disabledOpacity)
                    .scaleEffect(configuration.isPressed ? Motion.pressedScale : 1.0)
                    .animation(Motion.standard, value: configuration.isPressed)
            }
        }
    }
}

#Preview {
    AmountKeypad(submitTitle: "Save", onDigit: { _ in }, onDelete: {}, onSubmit: {})
        .padding(Spacing.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.canvas)
        .preferredColorScheme(.dark)
}
