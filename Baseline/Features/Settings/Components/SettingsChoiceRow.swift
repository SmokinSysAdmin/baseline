import SwiftUI

/// A titled row whose control is a segmented choice, with an optional line of
/// explanation underneath.
///
/// ## Why ``ScopeSelector`` and not `Picker(…).pickerStyle(.segmented)`
///
/// The stock segmented picker is `UISegmentedControl` in a wrapper, and it takes
/// almost none of its colour from SwiftUI: the selected segment's fill, the
/// unselected titles and the track all come from `UIKit` appearance proxies. On this
/// app's dark, teal-leaning canvas that produces a control that looks like it
/// belongs to a different app — and the fix is a global
/// `UISegmentedControl.appearance()` mutation at launch, which is process-wide,
/// invisible from the call site, and would silently restyle any other segmented
/// control the app ever gains. ``ScopeSelector`` is already in the design system,
/// already draws from ``Palette``, and already takes exactly the `[String]` plus
/// `Binding<Int>` that both of this screen's choices have.
///
/// ## Why an index binding rather than a generic `Hashable` selection
///
/// Because that is ``ScopeSelector``'s contract, and the mapping between an index
/// and a value has to live somewhere that a test can reach. ``SettingsViewModel``
/// owns both mappings — `index(of:)` / `appearance(at:)` for the theme, and
/// `weekStartIndex` for the week start — and both are covered there. Re-declaring a
/// generic selection here would move that mapping into a view body, which is the one
/// place in the app where nothing can assert on it.
///
/// ## Why the footnote is optional and changes with the selection
///
/// Both uses have something to say about exactly one of their options: the theme
/// control explains that the palette is drawn dark-first, but only when Light is
/// picked, and the week-start control says what "Automatic" resolves to, but only
/// while Automatic is the answer. A permanent caption under a control that
/// contradicts the current selection reads as a rendering bug, so the caller passes
/// `nil` when there is nothing to add.
struct SettingsChoiceRow: View {

    private let title: String
    private let options: [String]
    private let footnote: String?
    @Binding private var selectedIndex: Int

    /// - Parameters:
    ///   - title: What is being chosen. Sits above the control, not beside it —
    ///     three segments and a label do not fit on one line at larger type sizes.
    ///   - options: Segment titles, in the order their values are indexed. Always
    ///     derived from an enum's `allCases` by the caller, never written out.
    ///   - selectedIndex: Position of the current choice.
    ///   - footnote: A line about the *current* selection, or `nil`.
    init(
        title: String,
        options: [String],
        selectedIndex: Binding<Int>,
        footnote: String? = nil
    ) {
        self.title = title
        self.options = options
        self._selectedIndex = selectedIndex
        self.footnote = footnote
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title)
                .font(Typography.label)
                .foregroundStyle(Palette.textPrimary)

            // Deliberately left as its own accessibility container rather than
            // being given a label here: each segment is a `Button` carrying its own
            // `.isSelected` trait, and an `.accessibilityLabel` on the enclosing
            // stack would speak one string over the top of three independently
            // selectable elements.
            ScopeSelector(titles: options, selectedIndex: $selectedIndex)

            if let footnote {
                SettingsFootnote(footnote)
            }
        }
        .frame(minHeight: Spacing.rowMinHeight)
        .padding(.vertical, Spacing.xs)
    }
}

#Preview {
    List {
        SwiftUI.Section {
            SettingsChoiceRow(
                title: "Theme",
                options: AppAppearance.allCases.map(\.displayName),
                selectedIndex: .constant(2)
            )
            .settingsRowChrome()

            SettingsChoiceRow(
                title: "Week starts on",
                options: WeekStartPreference.allCases.map(\.displayName),
                selectedIndex: .constant(0),
                footnote: "Your region starts the week on Sunday."
            )
            .settingsRowChrome()
        } header: {
            SectionHeader(title: "Appearance")
                .settingsHeaderChrome()
        }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
