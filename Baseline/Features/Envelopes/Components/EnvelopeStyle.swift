import SwiftUI

/// Words and figures for the envelope screens, kept in one place so the phone
/// says what the website says.
enum EnvelopeStyle {

    /// A signed amount in minor units, as a balance is written.
    static func text(_ minorUnits: Int, currencyCode: String) -> String {
        AccountBalanceStyle.text(Money(minorUnits: minorUnits), currencyCode: currencyCode)
    }

    static func tone(_ minorUnits: Int) -> AmountTone {
        minorUnits < 0 ? .negative : .neutral
    }

    /// `2026-12-24` as "Dec 24, 2026", read at noon so no time zone moves the day.
    static func dayLabel(_ day: String, calendar: Calendar) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        else { return day }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "Since Dec 15, 2026: $52.50 spent, $20.00 added" — what changed since
    /// the starting amount.
    static func summary(_ envelope: Envelope, currencyCode: String, calendar: Calendar) -> String {
        guard let asOf = envelope.asOf else { return "No amount yet" }
        var parts: [String] = []
        if envelope.spent != 0 { parts.append("\(text(envelope.spent, currencyCode: currencyCode)) spent") }
        if envelope.added != 0 {
            parts.append("\(text(abs(envelope.added), currencyCode: currencyCode)) \(envelope.added > 0 ? "added" : "taken out")")
        }
        if envelope.refunded != 0 { parts.append("\(text(envelope.refunded, currencyCode: currencyCode)) refunded") }
        return "Since \(dayLabel(asOf, calendar: calendar)): \(parts.isEmpty ? "no changes" : parts.joined(separator: ", "))"
    }

    /// One history line: what the entry did.
    static func describe(_ entry: EnvelopeEntrySnapshot, currencyCode: String, calendar: Calendar) -> String {
        switch entry.kind {
        case .start:
            return "Set to \(text(entry.amountMinorUnits, currencyCode: currencyCode)) from \(dayLabel(entry.asOf ?? "", calendar: calendar))"
        case .adjust:
            let amount = text(abs(entry.amountMinorUnits), currencyCode: currencyCode)
            if entry.moveID != nil {
                return entry.amountMinorUnits > 0 ? "\(amount) moved in" : "\(amount) moved out"
            }
            return entry.amountMinorUnits > 0 ? "\(amount) added" : "\(amount) taken out"
        }
    }

    static func tint(_ category: CategorySnapshot) -> Color {
        LedgerStyle.tint(forHex: category.colorHex)
    }
}
