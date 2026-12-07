import Foundation

/// Converts dates to and from the text stored in the local database.
///
/// Writes are always UTC ISO 8601 with milliseconds
/// (`2026-12-07T15:04:05.123Z`), which Postgres accepts for `timestamptz`.
/// Reads also accept what PowerSync streams down from Postgres, which uses a
/// space instead of the `T` and may carry microseconds or no fraction at all.
enum LedgerDateCoding {

    static func string(from date: Date) -> String {
        date.formatted(writeStyle)
    }

    /// `nil` for text that is not a timestamp, never a guess.
    static func date(from text: String) -> Date? {
        var normalized = text.trimmingCharacters(in: .whitespaces)
        if normalized.count > 10 {
            let separator = normalized.index(normalized.startIndex, offsetBy: 10)
            if normalized[separator] == " " {
                normalized.replaceSubrange(separator...separator, with: "T")
            }
        }
        normalized = trimmedFraction(normalized)
        if normalized.hasSuffix("+00") {
            normalized += ":00"
        }
        return (try? Date(normalized, strategy: readWithFraction))
            ?? (try? Date(normalized, strategy: readWithoutFraction))
    }

    private static let writeStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt)
    private static let readWithFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let readWithoutFraction = Date.ISO8601FormatStyle()

    /// Foundation's ISO 8601 parser takes at most three fractional digits;
    /// Postgres sends up to six. Sub-millisecond precision is dropped.
    private static func trimmedFraction(_ text: String) -> String {
        guard let dot = text.firstIndex(of: ".") else { return text }
        let digitsEnd = text[text.index(after: dot)...].firstIndex { !$0.isNumber } ?? text.endIndex
        let digits = text[text.index(after: dot)..<digitsEnd]
        guard digits.count > 3 else { return text }
        return String(text[..<dot]) + "." + digits.prefix(3) + text[digitsEnd...]
    }
}
