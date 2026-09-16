import SwiftUI

/// The accounts a user works with day to day, as a row of tiles that scrolls sideways.
///
/// ## Why the balances arrive as a dictionary
/// `HomeViewModel.accountBalances` folds the entire ledger every time it is read, and
/// `balance(for:)` is a lookup *into that fold* — so calling it once per tile would
/// re-fold the whole ledger once per tile. The screen reads it once and hands the
/// finished `[UUID: Money]` down here, and each tile does a dictionary lookup. Same
/// argument as `AccountRow`, one level further out.
///
/// ## Why sideways rather than a wrapping grid
/// A grid of four tiles reflows into one, two or four columns depending on Dynamic Type
/// and device width, which makes the dashboard's vertical rhythm unpredictable — the
/// section below it would sit in a different place for every user. A single scrolling
/// row is exactly one tile tall for everyone.
struct AccountStripe: View {

    private let accounts: [AccountSnapshot]
    private let balances: [UUID: Money]
    private let hiddenCount: Int
    private let balancesHidden: Bool
    private let onSelect: (UUID) -> Void
    private let onShowMore: () -> Void

    /// - Parameters:
    ///   - accounts: The tiles to show, already filtered and capped.
    ///   - balances: Every account's balance, computed once by the caller.
    ///   - hiddenCount: How many open accounts did not fit. Above zero, a final tile
    ///     says so rather than the list simply ending.
    ///   - balancesHidden: Privacy mode, passed in so this previews from plain values.
    ///   - onSelect: Opens one account.
    ///   - onShowMore: Opens the screen that manages all of them.
    init(
        accounts: [AccountSnapshot],
        balances: [UUID: Money],
        hiddenCount: Int,
        balancesHidden: Bool,
        onSelect: @escaping (UUID) -> Void,
        onShowMore: @escaping () -> Void
    ) {
        self.accounts = accounts
        self.balances = balances
        self.hiddenCount = hiddenCount
        self.balancesHidden = balancesHidden
        self.onSelect = onSelect
        self.onShowMore = onShowMore
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: Spacing.m) {
                ForEach(accounts) { account in
                    Button {
                        onSelect(account.id)
                    } label: {
                        tile(for: account)
                    }
                    // `.plain` because the default button style tints the whole label
                    // blue and dims it on press — both of which would fight the card.
                    .buttonStyle(.plain)
                }

                if hiddenCount > 0 {
                    Button(action: onShowMore) {
                        moreTile
                    }
                    .buttonStyle(.plain)
                }
            }
            // A hair of vertical padding so the cards' hairline borders are not clipped
            // by the scroll view's own bounds.
            .padding(.vertical, Spacing.hair)
        }
    }

    // MARK: - Tiles

    private func tile(for account: AccountSnapshot) -> some View {
        SurfaceCard(padding: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                SymbolBadge(
                    symbolName: account.symbolName,
                    tint: LedgerStyle.tint(forHex: account.colorHex),
                    size: .small
                )

                Text(account.name)
                    .font(Typography.label)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)

                ShieldedAmountLabel(
                    text: AccountBalanceStyle.text(
                        balance(for: account),
                        currencyCode: account.currencyCode
                    ),
                    isShielded: balancesHidden,
                    tone: AccountBalanceStyle.tone(for: balance(for: account)),
                    emphasis: .row
                )
            }
        }
        .frame(width: HomeStyle.accountTileWidth)
        .frame(minHeight: Spacing.rowMinHeight)
        // Without this only the glyph and the text are tappable, so a tap on the card's
        // padding — most of its area — does nothing.
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The affordance for accounts the stripe could not fit.
    ///
    /// It goes to the same place the section header's Manage control does. An "and 3
    /// more" that was not tappable would be a dead end, and a second, different
    /// destination for the same idea would be one more thing to learn.
    private var moreTile: some View {
        SurfaceCard(padding: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                SymbolBadge(symbolName: "ellipsis.circle.fill", tint: Palette.brand, size: .small)

                Text("+\(hiddenCount) more")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)

                Text("See all accounts")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(width: HomeStyle.accountTileWidth)
        .frame(minHeight: Spacing.rowMinHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(hiddenCount) more accounts")
    }

    /// Zero for an id the fold has not seen, matching `HomeViewModel.balance(for:)`: the
    /// tile is about to leave the stripe on the next query pass anyway, and a blank
    /// column in the meantime reads as a figure that failed to load.
    private func balance(for account: AccountSnapshot) -> Money {
        balances[account.id] ?? .zero
    }
}

#Preview {
    let everyday = AccountSnapshot(
        name: "Everyday",
        kind: .cash,
        symbolName: "banknote.fill",
        colorHex: "#166E74",
        sortIndex: 0
    )
    let visa = AccountSnapshot(
        name: "Visa",
        kind: .card,
        symbolName: "creditcard.fill",
        sortIndex: 1
    )

    AccountStripe(
        accounts: [everyday, visa],
        balances: [
            everyday.id: Money(minorUnits: 248_000),
            visa.id: Money(minorUnits: -32_450)
        ],
        hiddenCount: 3,
        balancesHidden: false,
        onSelect: { _ in },
        onShowMore: { }
    )
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
