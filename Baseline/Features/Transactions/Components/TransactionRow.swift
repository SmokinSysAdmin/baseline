import SwiftUI

/// Presentation helpers shared by every screen in the Transactions feature.
///
/// ## Why these live here rather than in the design system
/// `Baseline/DesignSystem` is deliberately domain-free: `AmountLabel` takes a
/// `String`, not a `Money`, so the tokens layer never has to know what a
/// currency or a `TransactionKind` is. Something still has to bridge the two,
/// and that bridge belongs to the feature that needs it. Keeping it in one
/// `enum` next to the row that uses it most means the ledger, the day header,
/// the detail screen and the editor all format money the same way instead of
/// each reaching for `MoneyFormatter` with slightly different options.
enum LedgerStyle {

    /// A transaction's magnitude rendered for display.
    ///
    /// `signStyle` defaults to `.alwaysShowPlus` because a ledger column reads
    /// far better when money in is explicitly marked: colour alone carries the
    /// direction for a sighted user in good light and for nobody else.
    ///
    /// The locale is a parameter with a `Locale.current` default rather than
    /// being read inside the function, so a caller that needs a fixed locale
    /// (a snapshot test, a preview) can pass one.
    static func amountText(
        _ money: Money,
        kind: TransactionKind,
        currencyCode: String,
        signStyle: MoneySignStyle = .alwaysShowPlus,
        locale: Locale = .current
    ) -> String {
        MoneyFormatter(currencyCode: currencyCode, locale: locale, signStyle: signStyle)
            .string(for: money.magnitude, kind: kind)
    }

    /// An already-signed figure — a day's net, a running total — rendered with
    /// its sign.
    ///
    /// `Money` arithmetic can produce a negative value even though no
    /// user-entered amount ever is (see `Money`'s sign convention), so the
    /// direction is recovered from the sign here and handed to `MoneyFormatter`
    /// as a `TransactionKind`. Zero is treated as income, which formats without
    /// any sign at all, so a day that nets out exactly reads "$0.00".
    static func netText(
        _ net: Money,
        currencyCode: String,
        locale: Locale = .current
    ) -> String {
        amountText(
            net,
            kind: net.isNegative ? .expense : .income,
            currencyCode: currencyCode,
            locale: locale
        )
    }

    /// The tone an amount of this kind should be drawn in.
    static func tone(for kind: TransactionKind) -> AmountTone {
        kind.sign > 0 ? .positive : .negative
    }

    /// The tone a signed net should be drawn in: neutral at exactly zero, so a
    /// day that balances is not coloured as if something happened.
    static func netTone(for net: Money) -> AmountTone {
        if net.isZero { return .neutral }
        return net.isNegative ? .negative : .positive
    }

    /// A colour from a persisted hex string, falling back to the brand teal.
    ///
    /// `Color.fromHex` falls back to mid grey for anything unparseable, which is
    /// the right choice for a colour the user picked and wrong for one they
    /// never did: a snapshot whose `categoryColorHex` is `""` (every
    /// uncategorised row, and every seeded record that left the colour alone)
    /// would render a row of dead grey badges. Validating first and falling back
    /// to a token keeps those rows on-brand. This is not a raw colour literal —
    /// the hex here is always user data arriving from the store.
    static func tint(forHex hex: String) -> Color {
        HexColor.components(hex) == nil ? Palette.brand : Color.fromHex(hex)
    }
}

/// One ledger entry, as it appears in the transaction list.
///
/// Leading category badge, a two-line label, and the signed amount on the
/// trailing edge through `ShieldedAmountLabel` so privacy mode masks it without
/// the column changing width.
///
/// ## Why the row takes `balancesHidden` instead of reading it
/// The flag lives on `AppEnvironment`, which this view could read from the
/// environment. It does not, for two reasons: a row is rendered dozens of times
/// per screen and an environment lookup per row buys nothing over one lookup in
/// the list, and a row that depends on the whole app environment cannot be
/// previewed or reused without it.
struct TransactionRow: View {

    private let snapshot: TransactionSnapshot
    private let balancesHidden: Bool

    init(snapshot: TransactionSnapshot, balancesHidden: Bool) {
        self.snapshot = snapshot
        self.balancesHidden = balancesHidden
    }

    var body: some View {
        HStack(spacing: Spacing.m) {
            SymbolBadge(
                symbolName: snapshot.categorySymbolName,
                tint: LedgerStyle.tint(forHex: snapshot.categoryColorHex)
            )

            VStack(alignment: .leading, spacing: Spacing.hair) {
                Text(title)
                    .font(Typography.titleM)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)

                Text(subtitle)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
                    .lineLimit(1)

                if !snapshot.isReconciled {
                    Text("Not reconciled")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.caution)
                }
            }

            Spacer(minLength: Spacing.s)

            ShieldedAmountLabel(
                text: amountText,
                isShielded: balancesHidden,
                tone: LedgerStyle.tone(for: snapshot.kind),
                emphasis: .row
            )
        }
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: Spacing.rowMinHeight)
        // Without this the tappable area is only the glyphs and text, so a tap
        // in the gap between the label and the amount does nothing.
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: - Labels

    /// What the user typed, in the order they are most likely to recognise:
    /// payee first, then the memo, then the category as a last resort. A row
    /// with an empty payee *and* an empty note is ordinary — the keypad-first
    /// editor lets someone record an amount and nothing else — so there is
    /// always a third option rather than a blank line.
    private var title: String {
        if !snapshot.payee.isEmpty { return snapshot.payee }
        if !snapshot.note.isEmpty { return snapshot.note }
        return snapshot.categoryName
    }

    /// Category and account, the two facts a ledger row is scanned for after
    /// the amount. The note joins them only when the payee already took the
    /// title, so nothing is printed twice.
    private var subtitle: String {
        var parts = [snapshot.categoryName, snapshot.accountName]
        if !snapshot.payee.isEmpty, !snapshot.note.isEmpty {
            parts.append(snapshot.note)
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var amountText: String {
        LedgerStyle.amountText(
            snapshot.amount,
            kind: snapshot.kind,
            currencyCode: snapshot.currencyCode
        )
    }
}

#Preview {
    VStack(spacing: Spacing.s) {
        TransactionRow(
            snapshot: TransactionSnapshot(
                amount: Money(minorUnits: 4_285),
                kind: .expense,
                date: Date(),
                note: "weekly shop",
                payee: "Corner Market",
                accountName: "Everyday",
                categoryName: "Groceries",
                categorySymbolName: "cart.fill",
                categoryColorHex: "#166E74"
            ),
            balancesHidden: false
        )
        TransactionRow(
            snapshot: TransactionSnapshot(
                amount: Money(minorUnits: 412_000),
                kind: .income,
                date: Date(),
                payee: "Monthly pay",
                accountName: "Everyday",
                categoryName: "Salary",
                categorySymbolName: "briefcase.fill"
            ),
            balancesHidden: true
        )
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
