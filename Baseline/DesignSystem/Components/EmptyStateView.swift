import SwiftUI

/// What a screen shows before it has any data.
///
/// A large tinted badge, a plain-language title, one sentence of explanation,
/// and at most one action.  The copy is the caller's job; the restraint is
/// this view's job -- an empty state that lists three things to try is not an
/// empty state, it is a menu.
///
/// The symbol sits in a teal badge rather than being a lone grey glyph, so a
/// brand-new install still looks like this app and not like a failure.
struct EmptyStateView: View {

    private let symbolName: String
    private let title: String
    private let message: String
    private let actionTitle: String?
    private let onAction: (() -> Void)?

    init(
        symbolName: String = "tray",
        title: String,
        message: String,
        actionTitle: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.symbolName = symbolName
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.onAction = onAction
    }

    var body: some View {
        VStack(spacing: Spacing.l) {
            SymbolBadge(symbolName: symbolName, tint: Palette.brand, size: .large)

            VStack(spacing: Spacing.s) {
                Text(title)
                    .font(Typography.titleL)
                    .foregroundStyle(Palette.textPrimary)
                    .multilineTextAlignment(.center)

                Text(message)
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }

            if let actionTitle {
                Button(actionTitle) {
                    onAction?()
                }
                .buttonStyle(PrimaryButtonStyle(expands: false))
                .padding(.top, Spacing.xs)
            }
        }
        .padding(Spacing.xxl)
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    EmptyStateView(
        symbolName: "tray",
        title: "Nothing here yet",
        message: "Add your first transaction and this month's summary will fill in.",
        actionTitle: "Add transaction"
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
