import SwiftUI

/// The measurements every Settings row shares.
///
/// One constant rather than an `EdgeInsets` literal per row, because the Settings
/// tab is two screens' worth of rows and a row whose leading inset is `Spacing.l`
/// instead of `Spacing.screenMargin` does not look broken — it looks like the
/// section above it is indented, which is the kind of drift nobody files a bug
/// about and nobody can find later either.
///
/// The values are deliberately identical to the ones `AccountListView` writes out
/// by hand, so a Settings row and an account row line up when the user pushes from
/// one to the other.
enum SettingsRowMetrics {

    /// Horizontal screen margin, minimal vertical padding.
    ///
    /// The vertical inset is `Spacing.xs` and not something roomier because the
    /// rows themselves carry `Spacing.rowMinHeight`; padding on top of a minimum
    /// height is how a settings list ends up scrolling for no reason.
    static let insets = EdgeInsets(
        top: Spacing.xs,
        leading: Spacing.screenMargin,
        bottom: Spacing.xs,
        trailing: Spacing.screenMargin
    )
}

extension View {

    /// The three `listRow…` modifiers every Settings row needs, in one call.
    ///
    /// ## Why `Palette.canvas` and not `Color.clear`
    ///
    /// A `clear` row background lets `List`'s own material show through, and on a
    /// near-black canvas that reads as a faint grey stripe behind every row —
    /// visible only on device, never in a screenshot of the light scheme. Painting
    /// the canvas colour explicitly is what keeps the list flat.
    ///
    /// ## Why the separators are hidden
    ///
    /// This design separates *groups*, not rows: ``SectionHeader`` carries the
    /// boundary with its teal rule, and a hairline under every row on top of that
    /// turns a settings screen into a spreadsheet. Same argument, and the same
    /// call, as `TransactionListView`.
    func settingsRowChrome() -> some View {
        listRowInsets(SettingsRowMetrics.insets)
            .listRowBackground(Palette.canvas)
            .listRowSeparator(.hidden)
    }

    /// The single modifier a ``SectionHeader`` needs inside these lists.
    ///
    /// Deliberately *not* the full row chrome: a header that also set a row
    /// background would paint over the small amount of breathing room `List` puts
    /// around a section head, and `AccountListView` already established that the
    /// insets alone are enough.
    func settingsHeaderChrome() -> some View {
        listRowInsets(SettingsRowMetrics.insets)
    }
}

/// The quiet line of explanation that sits under a control or closes a section.
///
/// ## Why this is a type and not a `Text` with three modifiers
///
/// Because it is written eight times across the two Settings screens, and the one
/// modifier that matters is the one that is easiest to forget:
/// `.fixedSize(horizontal: false, vertical: true)`. Without it a caption inside a
/// `List` row shrinks to a single truncated line at large Dynamic Type sizes
/// instead of wrapping — so the sentence explaining why a control is disabled is
/// exactly the sentence that disappears for the users most likely to need it.
struct SettingsFootnote: View {

    private let text: String

    /// Unlabelled, because `SettingsFootnote("…")` reads as the sentence it is.
    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(Typography.caption)
            .foregroundStyle(Palette.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    List {
        SwiftUI.Section {
            SettingsFootnote("Amounts follow each account's own currency. Baseline doesn't convert between them.")
                .settingsRowChrome()
        } header: {
            SectionHeader(title: "Your money")
                .settingsHeaderChrome()
        }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
