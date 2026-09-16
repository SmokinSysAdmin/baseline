import SwiftUI

/// One settings row that pushes a screen: a tinted badge, a title, and a subtitle
/// that says what is behind the row without making the user open it.
///
/// ## Why the route is generic instead of a `SettingsRoute`
///
/// Only ``SettingsRoute`` values are passed today, and naming that type here would
/// compile — right up to the first settings-shaped row on another stack.
/// `NavigationStack`'s typed destinations are per-stack by design (`AppRoutes.swift`
/// explains why there are five route enums and not one), so a row component that
/// names one of them is a row component the other four tabs have to copy-paste.
/// `Route: Hashable` is precisely what `NavigationLink(value:)` already demands, so
/// the generic costs nothing and closes that door.
///
/// ## Why nothing here draws a chevron
///
/// A `NavigationLink` inside a `List` draws the system disclosure indicator itself,
/// and there is no API to turn it off. A hand-drawn `chevron.right` next to it
/// gives **two** chevrons on every row — a defect no unit test can see, that the
/// Linux-side validators cannot see either, and that first shows up on a device.
/// Every other pushable row in the app (`TransactionRow` under
/// `TransactionListView`, `AccountRow` under `AccountListView`) leans on the system
/// indicator, so this one does too, and the rows match.
///
/// ## Why the subtitle is a `String?` and not a count
///
/// Three of the five uses show "4 accounts" and one shows
/// "App lock on · Balances visible". A `count: Int` parameter would drag
/// pluralisation into this file — where `SettingsViewModel.itemCountLabel` already
/// does it in one tested place — and would leave the privacy row with nowhere to
/// put a sentence that is not a count at all.
struct SettingsRowLink<Route: Hashable>: View {

    private let title: String
    private let subtitle: String?
    private let symbolName: String
    private let tint: Color
    private let route: Route

    /// - Parameters:
    ///   - title: The row's name. Short: it shares a line with nothing else.
    ///   - subtitle: A live line describing what is behind the row, or `nil`.
    ///   - symbolName: Passed through `IconCatalog.resolved(_:)` by ``SymbolBadge``,
    ///     so an unvouched name draws a question mark instead of an invisible gap.
    ///   - tint: Badge colour. Teal unless a row has a reason to differ.
    ///   - route: The value appended to the enclosing stack's path.
    init(
        title: String,
        subtitle: String? = nil,
        symbolName: String,
        tint: Color = Palette.brand,
        route: Route
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.tint = tint
        self.route = route
    }

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: Spacing.m) {
                SymbolBadge(symbolName: symbolName, tint: tint)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(title)
                        .font(Typography.label)
                        .foregroundStyle(Palette.textPrimary)

                    if let subtitle {
                        Text(subtitle)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.textTertiary)
                            // Lets a two-clause subtitle wrap rather than
                            // truncate. "App lock on · Balances visible" is
                            // already close to the width of a phone at the
                            // accessibility type sizes.
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: Spacing.s)
            }
            // A minimum rather than a fixed height: the row has to grow when the
            // subtitle wraps, and a fixed frame would clip the second line.
            .frame(minHeight: Spacing.rowMinHeight)
            // Without this the tappable area is the glyphs and text only, so a tap
            // in the empty space beside a short title does nothing at all.
            .contentShape(Rectangle())
        }
    }
}

#Preview {
    NavigationStack {
        List {
            SwiftUI.Section {
                SettingsRowLink(
                    title: "Accounts",
                    subtitle: "4 accounts",
                    symbolName: "banknote.fill",
                    route: SettingsRoute.accounts
                )
                .settingsRowChrome()

                SettingsRowLink(
                    title: "Recurring",
                    subtitle: "No recurring items",
                    symbolName: "arrow.triangle.2.circlepath",
                    route: SettingsRoute.recurring
                )
                .settingsRowChrome()

                SettingsRowLink(
                    title: "App lock & balances",
                    subtitle: "App lock on · Balances visible",
                    symbolName: "lock.fill",
                    route: SettingsRoute.privacy
                )
                .settingsRowChrome()
            } header: {
                SectionHeader(title: "Your money")
                    .settingsHeaderChrome()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.canvas)
        .navigationTitle("Settings")
    }
    .preferredColorScheme(.dark)
}
