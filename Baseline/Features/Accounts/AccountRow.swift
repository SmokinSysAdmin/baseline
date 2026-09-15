import SwiftUI

/// How an account *balance* is turned into text and colour.
///
/// ## Why this is not `LedgerStyle.netText(_:currencyCode:)`
/// A ledger's day total reads better with an explicit `+` in front of a
/// positive figure — money arrived, and the plus says so. A balance is not an
/// event, it is a position, and "+$248.00" in a list of accounts reads as a
/// change rather than as what is there. So balances format with
/// `MoneySignStyle.minusOnly`: a negative balance keeps its minus (a card in
/// debt must never look like an asset), and a positive one is printed plain.
///
/// `Money` carries no sign of its own for user input (see `Money`'s sign
/// convention), so the direction is recovered from the arithmetic result's sign
/// and handed to `MoneyFormatter` as a `TransactionKind`. Every figure on every
/// account screen goes through here, so there is one spelling of a balance in
/// the app rather than one per view.
enum AccountBalanceStyle {

    /// A signed balance, rendered for display.
    ///
    /// The locale is a parameter with a `Locale.current` default so a preview or
    /// a future snapshot test can pin it.
    static func text(_ balance: Money, currencyCode: String, locale: Locale = .current) -> String {
        MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: .minusOnly)
            .string(for: balance.magnitude, kind: balance.isNegative ? .expense : .income)
    }

    /// Neutral ink for anything at or above zero, red for a negative position.
    ///
    /// Positive balances are deliberately *not* green: on the accounts screen
    /// almost every row is positive, and a wall of green leaves nothing for the
    /// one row that matters to stand out from.
    static func tone(for balance: Money) -> AmountTone {
        balance.isNegative ? .negative : .neutral
    }
}

/// One account as it appears in the accounts list: icon, name, what kind of
/// account it is, and its balance.
///
/// ## Why the row is handed its balance instead of computing one
/// A balance is an account's opening balance plus the signed sum of every
/// transaction posted to it — `AccountBalanceCalculator`'s job, and it needs the
/// whole ledger to do it. A row that computed its own would either traverse a
/// relationship per row (a fetch per row, on a screen that shows every account)
/// or re-fold the ledger once per row. ``AccountListViewModel`` folds it once
/// for the whole screen and hands each row the answer.
///
/// `balancesHidden` is likewise passed in rather than read from
/// `AppEnvironment`, so this row can be previewed from three plain values and
/// does not depend on the whole app being assembled.
struct AccountRow: View {

    private let account: AccountSnapshot
    private let balance: Money
    private let balancesHidden: Bool

    init(account: AccountSnapshot, balance: Money, balancesHidden: Bool) {
        self.account = account
        self.balance = balance
        self.balancesHidden = balancesHidden
    }

    var body: some View {
        HStack(spacing: Spacing.m) {
            SymbolBadge(
                symbolName: account.symbolName,
                tint: LedgerStyle.tint(forHex: account.colorHex)
            )

            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text(account.name)
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: Spacing.s)

            ShieldedAmountLabel(
                text: AccountBalanceStyle.text(balance, currencyCode: account.currencyCode),
                isShielded: balancesHidden,
                tone: AccountBalanceStyle.tone(for: balance),
                emphasis: .row
            )
        }
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: Spacing.rowMinHeight)
        // Without this only the glyphs and text are tappable, so a tap in the
        // gap between the name and the balance does nothing.
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Kind and currency, plus a word for the archived state.
    ///
    /// The currency code is printed even in a single-currency setup: it is the
    /// only thing on the row that explains why the totals header keeps two
    /// figures apart instead of adding them up.
    private var subtitle: String {
        var parts = [account.kind.displayName, account.currencyCode]
        if account.isArchived {
            parts.append("Hidden")
        }
        return parts.joined(separator: " · ")
    }
}

#Preview {
    VStack(spacing: Spacing.s) {
        AccountRow(
            account: AccountSnapshot(
                name: "Everyday",
                kind: .cash,
                openingBalance: Money(minorUnits: 248_000),
                symbolName: "banknote.fill",
                colorHex: ColorPickerGrid.defaultSwatchHex
            ),
            balance: Money(minorUnits: 248_000),
            balancesHidden: false
        )
        AccountRow(
            account: AccountSnapshot(
                name: "Visa",
                kind: .card,
                symbolName: "creditcard.fill",
                isArchived: true
            ),
            balance: Money(minorUnits: -32_450),
            balancesHidden: false
        )
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
