import Foundation

/// One change to an envelope, as stored in `envelope_entries`.
///
/// Envelope balances are never stored. They are worked out from these entries
/// and the ledger by ``EnvelopeCalculator``, the same way the website does, so
/// every device shows the same figure.
struct EnvelopeEntrySnapshot: Identifiable, Equatable, Hashable, Sendable {

    enum Kind: String, Sendable {
        /// What is in the envelope on ``EnvelopeEntrySnapshot/asOf``, typed in.
        case start
        /// Money added (positive) or taken out (negative).
        case adjust
    }

    let id: UUID
    let categoryID: UUID
    let kind: Kind

    /// Minor units, signed: a start may be negative (overspent), an
    /// adjustment is negative when money was taken out.
    let amountMinorUnits: Int

    /// For a start only: the calendar day it counts from, `yyyy-MM-dd`.
    /// Spending dated after this day comes out of the envelope.
    let asOf: String?

    /// Shared by the two halves of a move between envelopes.
    let moveID: UUID?

    let note: String
    let occurredAt: Date

    init(
        id: UUID = UUID(),
        categoryID: UUID,
        kind: Kind,
        amountMinorUnits: Int,
        asOf: String? = nil,
        moveID: UUID? = nil,
        note: String = "",
        occurredAt: Date
    ) {
        self.id = id
        self.categoryID = categoryID
        self.kind = kind
        self.amountMinorUnits = amountMinorUnits
        self.asOf = asOf
        self.moveID = moveID
        self.note = note
        self.occurredAt = occurredAt
    }
}
