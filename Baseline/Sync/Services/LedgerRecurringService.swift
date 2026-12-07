import Foundation

/// Recurring rules: editing them, and posting their due occurrences as
/// transactions. The PowerSync counterpart of `RecurringRuleWriter` and
/// `RecurringPostingService`, with the same rules.
///
/// Posting is safe to run on every phone in the household at once: each
/// occurrence's transaction id is derived from the household and the
/// occurrence (``LedgerIDs/postedOccurrence(household:occurrenceKey:)``), so
/// two phones posting the same bill offline upload the same row.
struct LedgerRecurringService {

    static let defaultBackfillLimit = 24

    let writer: LedgerWriter
    var validator = RecurringRuleDraftValidator()
    var scheduler = RecurrenceScheduler()

    // MARK: - Editing rules

    @discardableResult
    func create(
        _ draft: RecurringRuleDraft,
        accountID: UUID?,
        categoryID: UUID?,
        calendar: Calendar,
        now: Date = Date()
    ) async throws -> UUID {
        try validate(draft)
        let id = UUID()
        let scheduler = self.scheduler
        try await writer.write("create recurring rule") { tx in
            try Self.requireReferences(tx, accountID: accountID, categoryID: categoryID)
            let rule = Self.snapshot(id: id, draft: draft, occurrenceIndex: 0, isActive: true,
                                     accountID: accountID, categoryID: categoryID)
            let nextDue = scheduler.nextDueDate(rule: rule, calendar: calendar) ?? draft.anchorDate
            let stamp = LedgerDateCoding.string(from: now)
            try tx.execute(
                """
                INSERT INTO recurring_rules (id, household_id, name, amount_minor_units, kind, cadence, anchor_date,
                    occurrence_index, next_due_date, end_date, is_active, auto_post, note, account_id, category_id,
                    created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 1, ?, ?, ?, ?, ?, ?)
                """,
                [id.ledgerText, tx.household, draft.name, draft.amount.magnitude.minorUnits, draft.kind.rawValue,
                 draft.cadence.rawValue, LedgerDateCoding.string(from: draft.anchorDate),
                 LedgerDateCoding.string(from: nextDue), draft.endDate.map(LedgerDateCoding.string(from:)),
                 draft.autoPost.ledgerFlag, draft.note, accountID?.ledgerText, categoryID?.ledgerText, stamp, stamp]
            )
        }
        return id
    }

    func update(
        _ id: UUID,
        with draft: RecurringRuleDraft,
        accountID: UUID?,
        categoryID: UUID?,
        calendar: Calendar
    ) async throws {
        try validate(draft)
        let scheduler = self.scheduler
        try await writer.write("update recurring rule") { tx in
            let existing = try Self.rule(tx, id)
            try Self.requireReferences(tx, accountID: accountID, categoryID: categoryID)
            let rule = Self.snapshot(id: id, draft: draft, occurrenceIndex: existing.occurrenceIndex,
                                     isActive: existing.isActive, accountID: accountID, categoryID: categoryID)
            let nextDue = scheduler.nextDueDate(rule: rule, calendar: calendar) ?? draft.anchorDate
            try tx.execute(
                """
                UPDATE recurring_rules SET name = ?, amount_minor_units = ?, kind = ?, cadence = ?, anchor_date = ?,
                    end_date = ?, auto_post = ?, note = ?, account_id = ?, category_id = ?, next_due_date = ?
                WHERE id = ? AND household_id = ?
                """,
                [draft.name, draft.amount.magnitude.minorUnits, draft.kind.rawValue, draft.cadence.rawValue,
                 LedgerDateCoding.string(from: draft.anchorDate), draft.endDate.map(LedgerDateCoding.string(from:)),
                 draft.autoPost.ledgerFlag, draft.note, accountID?.ledgerText, categoryID?.ledgerText,
                 LedgerDateCoding.string(from: nextDue), id.ledgerText, tx.household]
            )
        }
    }

    func setActive(_ id: UUID, isActive: Bool, calendar: Calendar) async throws {
        let scheduler = self.scheduler
        try await writer.write("set recurring rule active") { tx in
            let existing = try Self.rule(tx, id)
            let rule = existing.with(isActive: isActive)
            let nextDue = scheduler.nextDueDate(rule: rule, calendar: calendar) ?? existing.anchorDate
            try tx.execute(
                "UPDATE recurring_rules SET is_active = ?, next_due_date = ? WHERE id = ? AND household_id = ?",
                [isActive.ledgerFlag, LedgerDateCoding.string(from: nextDue), id.ledgerText, tx.household]
            )
        }
    }

    func delete(_ id: UUID) async throws {
        try await writer.write("delete recurring rule") { tx in
            try tx.requireRow("recurring_rules", id, entity: "Recurring rule")
            try tx.execute("DELETE FROM recurring_rules WHERE id = ? AND household_id = ?", [id.ledgerText, tx.household])
        }
    }

    // MARK: - Posting

    /// Posts every outstanding occurrence of every active auto-posting rule due
    /// at or before `asOf`, at most `limit` in total, earliest rules first.
    /// Returns how many transactions were inserted, so a repeat returns 0.
    @discardableResult
    func postDueOccurrences(
        asOf: Date,
        calendar: Calendar,
        limit: Int = LedgerRecurringService.defaultBackfillLimit
    ) async throws -> Int {
        guard limit > 0 else { return 0 }
        let scheduler = self.scheduler
        let household = writer.householdID
        return try await writer.write("post due recurrences") { tx in
            let rows = try tx.connection.getAll(
                sql: LedgerQueries.recurringRulesSQL + " AND is_active = 1 AND auto_post = 1",
                parameters: [tx.household],
                mapper: LedgerQueries.recurringRule
            ).sorted { $0.nextDueDate < $1.nextDueDate }

            var posted = 0
            for row in rows where posted < limit {
                posted += try Self.post(row.rule, tx, household: household, scheduler: scheduler,
                                        asOf: asOf, calendar: calendar, limit: limit - posted)
            }
            return posted
        }
    }

    /// Posts the next due occurrence of one rule, whether or not it auto-posts.
    @discardableResult
    func postSingle(ruleID: UUID, asOf: Date, calendar: Calendar) async throws -> Int {
        let scheduler = self.scheduler
        let household = writer.householdID
        return try await writer.write("post single recurrence") { tx in
            let rule = try Self.rule(tx, ruleID)
            return try Self.post(rule, tx, household: household, scheduler: scheduler,
                                 asOf: asOf, calendar: calendar, limit: 1)
        }
    }

    // MARK: - Private

    private static func post(
        _ rule: RecurringRuleSnapshot,
        _ tx: LedgerTransaction,
        household: UUID,
        scheduler: RecurrenceScheduler,
        asOf: Date,
        calendar: Calendar,
        limit: Int
    ) throws -> Int {
        let occurrences = scheduler.dueOccurrences(rule: rule, asOf: asOf, calendar: calendar, limit: limit)
        guard let last = occurrences.last else { return 0 }

        // A rule whose account has since been deleted posts without one.
        let currency = rule.accountID.flatMap { try? tx.accountCurrency($0) }
        let accountID = currency == nil ? nil : rule.accountID
        let stamp = LedgerDateCoding.string(from: asOf)

        var posted = 0
        for occurrence in occurrences {
            let key = occurrence.occurrenceKey
            // A blank key would match every manual transaction.
            guard !key.isEmpty else { continue }
            let existing = try tx.ids(
                "SELECT id FROM transactions WHERE household_id = ? AND occurrence_key = ? LIMIT 1",
                [tx.household, key]
            )
            guard existing.isEmpty else { continue }

            let id = LedgerIDs.postedOccurrence(household: household, occurrenceKey: key)
            try tx.execute(
                """
                INSERT INTO transactions (id, household_id, amount_minor_units, kind, date, note, payee,
                    currency_code, origin_rule_id, occurrence_key, account_id, category_id, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                [id.ledgerText, tx.household, rule.amount.magnitude.minorUnits, rule.kind.rawValue,
                 LedgerDateCoding.string(from: occurrence.date), rule.note, rule.name, currency ?? "USD",
                 rule.id.ledgerText, key, accountID?.ledgerText, try existingCategory(rule.categoryID, tx),
                 stamp, stamp]
            )
            posted += 1
        }

        // Advance past everything examined, including occurrences another phone
        // had already posted, so the next pass does not look at them again.
        let advanced = rule.with(occurrenceIndex: max(rule.occurrenceIndex, last.index + 1))
        if let nextDue = scheduler.nextDueDate(rule: advanced, calendar: calendar) {
            try tx.execute(
                "UPDATE recurring_rules SET occurrence_index = ?, next_due_date = ? WHERE id = ? AND household_id = ?",
                [advanced.occurrenceIndex, LedgerDateCoding.string(from: nextDue), rule.id.ledgerText, tx.household]
            )
        } else {
            try tx.execute(
                "UPDATE recurring_rules SET occurrence_index = ? WHERE id = ? AND household_id = ?",
                [advanced.occurrenceIndex, rule.id.ledgerText, tx.household]
            )
        }
        return posted
    }

    /// The category id if it still exists, so a posting never points at a
    /// deleted category.
    private static func existingCategory(_ id: UUID?, _ tx: LedgerTransaction) throws -> String? {
        guard let id else { return nil }
        return try tx.ids("SELECT id FROM categories WHERE id = ? AND household_id = ?", [id.ledgerText, tx.household]).first
    }

    private static func rule(_ tx: LedgerTransaction, _ id: UUID) throws -> RecurringRuleSnapshot {
        let row = try tx.connection.getOptional(
            sql: LedgerQueries.recurringRulesSQL + " AND id = ?",
            parameters: [tx.household, id.ledgerText],
            mapper: LedgerQueries.recurringRule
        )
        guard let row else { throw ServiceError.notFound(entity: "Recurring rule", id: id) }
        return row.rule
    }

    private static func requireReferences(_ tx: LedgerTransaction, accountID: UUID?, categoryID: UUID?) throws {
        if let accountID { try tx.requireRow("accounts", accountID, entity: "Account") }
        if let categoryID { try tx.requireRow("categories", categoryID, entity: "Category") }
    }

    private static func snapshot(
        id: UUID, draft: RecurringRuleDraft, occurrenceIndex: Int, isActive: Bool,
        accountID: UUID?, categoryID: UUID?
    ) -> RecurringRuleSnapshot {
        RecurringRuleSnapshot(
            id: id, name: draft.name, amount: draft.amount.magnitude, kind: draft.kind, cadence: draft.cadence,
            anchorDate: draft.anchorDate, occurrenceIndex: occurrenceIndex, endDate: draft.endDate,
            isActive: isActive, autoPost: draft.autoPost, note: draft.note,
            accountID: accountID, categoryID: categoryID
        )
    }

    private func validate(_ draft: RecurringRuleDraft) throws {
        let errors = validator.validate(draft)
        guard errors.isEmpty else { throw ServiceError.validationFailed(errors) }
    }
}

extension RecurringRuleSnapshot {

    func with(occurrenceIndex: Int? = nil, isActive: Bool? = nil) -> RecurringRuleSnapshot {
        RecurringRuleSnapshot(
            id: id, name: name, amount: amount, kind: kind, cadence: cadence, anchorDate: anchorDate,
            occurrenceIndex: occurrenceIndex ?? self.occurrenceIndex, endDate: endDate,
            isActive: isActive ?? self.isActive, autoPost: autoPost, note: note,
            accountID: accountID, categoryID: categoryID
        )
    }
}
