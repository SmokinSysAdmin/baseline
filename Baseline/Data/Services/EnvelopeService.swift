import Foundation

/// Sets, adds to, takes out of and moves money between envelopes. The same
/// changes the website's Envelopes page makes, written as `envelope_entries`
/// rows; balances are worked out by ``EnvelopeCalculator``.
struct EnvelopeService {

    let writer: LedgerWriter

    /// Sets what is in each envelope today, in one save. Spending dated after
    /// `asOf` (a `yyyy-MM-dd` day) comes out of it. Negative means overspent.
    func setAmounts(_ amounts: [(categoryID: UUID, amount: Int)], asOf: String, now: Date = Date()) async throws {
        guard !amounts.isEmpty else { return }
        try amounts.forEach { try Self.check($0.amount) }
        try await writer.write("set envelope amounts") { tx in
            for entry in amounts {
                try tx.requireRow("categories", entry.categoryID, entity: "Category")
                try insert(tx, categoryID: entry.categoryID, kind: .start, amount: entry.amount, asOf: asOf, now: now)
            }
        }
    }

    /// Adds money to an envelope (positive) or takes it out (negative).
    func adjust(_ categoryID: UUID, by amount: Int, note: String = "", now: Date = Date()) async throws {
        try Self.check(amount)
        guard amount != 0 else { throw ServiceError.refused(reason: "Enter an amount greater than zero.") }
        try await writer.write("change envelope") { tx in
            try tx.requireRow("categories", categoryID, entity: "Category")
            try insert(tx, categoryID: categoryID, kind: .adjust, amount: amount, note: note, now: now)
        }
    }

    /// Moves money from one envelope to another; both halves are saved together.
    func move(_ amount: Int, from source: UUID, to destination: UUID, now: Date = Date()) async throws {
        try Self.check(amount)
        guard amount > 0 else { throw ServiceError.refused(reason: "Enter an amount greater than zero.") }
        guard source != destination else {
            throw ServiceError.refused(reason: "Choose a different envelope to move the money to.")
        }
        let moveID = UUID()
        try await writer.write("move between envelopes") { tx in
            try tx.requireRow("categories", source, entity: "Category")
            try tx.requireRow("categories", destination, entity: "Category")
            try insert(tx, categoryID: source, kind: .adjust, amount: -amount, moveID: moveID, now: now)
            try insert(tx, categoryID: destination, kind: .adjust, amount: amount, moveID: moveID, now: now)
        }
    }

    /// Undoes an entry; for a move, both halves.
    func undo(_ entry: EnvelopeEntrySnapshot) async throws {
        try await writer.write("undo envelope change") { tx in
            if let moveID = entry.moveID {
                try tx.execute(
                    "DELETE FROM envelope_entries WHERE move_id = ? AND household_id = ?",
                    [moveID.ledgerText, tx.household]
                )
            } else {
                try tx.execute(
                    "DELETE FROM envelope_entries WHERE id = ? AND household_id = ?",
                    [entry.id.ledgerText, tx.household]
                )
            }
        }
    }

    // MARK: - Private

    private static func check(_ amount: Int) throws {
        guard abs(amount) <= ValidationRules.maxAmountMinorUnits else {
            throw ServiceError.refused(reason: "Enter a smaller amount.")
        }
    }

    private func insert(
        _ tx: LedgerTransaction, categoryID: UUID, kind: EnvelopeEntrySnapshot.Kind, amount: Int,
        asOf: String? = nil, moveID: UUID? = nil, note: String = "", now: Date
    ) throws {
        let trimmed = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        try tx.execute(
            """
            INSERT INTO envelope_entries (id, household_id, category_id, kind, amount_minor_units, as_of,
                move_id, note, occurred_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [UUID().ledgerText, tx.household, categoryID.ledgerText, kind.rawValue, amount, asOf,
             moveID?.ledgerText, trimmed.isEmpty ? nil : trimmed, LedgerDateCoding.string(from: now)]
        )
    }
}
