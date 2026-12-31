import PowerSync

/// The on-device SQLite layout PowerSync keeps in sync with Supabase.
///
/// Mirrors `supabase/migrations`, column for column. PowerSync adds the `id`
/// column itself (text). SQLite has no UUID, boolean or timestamp types, so:
/// UUIDs are lowercase text, booleans are integers 0/1, and timestamps are
/// ISO 8601 text written and read through ``LedgerDateCoding``.
///
/// `household_members` and `household_invites` are not here: membership is
/// decided on the server, and the device only ever sees the result of it.
enum LedgerSchema {

    static let households = Table(name: "households", columns: [
        .text("name"),
        .text("created_by"),
        .text("created_at"),
        .text("updated_at"),
    ])

    static let accounts = Table(name: "accounts", columns: [
        .text("household_id"),
        .text("name"),
        .text("kind"),
        .integer("opening_balance_minor_units"),
        .text("currency_code"),
        .text("symbol_name"),
        .text("color_hex"),
        .integer("sort_index"),
        .integer("is_archived"),
        .text("created_at"),
        .text("updated_at"),
    ])

    static let categories = Table(name: "categories", columns: [
        .text("household_id"),
        .text("name"),
        .text("symbol_name"),
        .text("color_hex"),
        .text("kind"),
        .integer("is_system"),
        .integer("sort_index"),
        .integer("is_archived"),
        .text("created_at"),
        .text("updated_at"),
    ])

    static let recurringRules = Table(name: "recurring_rules", columns: [
        .text("household_id"),
        .text("name"),
        .integer("amount_minor_units"),
        .text("kind"),
        .text("cadence"),
        .text("anchor_date"),
        .integer("occurrence_index"),
        .text("next_due_date"),
        .text("end_date"),
        .integer("is_active"),
        .integer("auto_post"),
        .text("note"),
        .text("account_id"),
        .text("category_id"),
        .text("created_at"),
        .text("updated_at"),
    ])

    static let transactions = Table(name: "transactions", columns: [
        .text("household_id"),
        .integer("amount_minor_units"),
        .text("kind"),
        .text("date"),
        .text("note"),
        .text("payee"),
        .text("currency_code"),
        .text("origin_rule_id"),
        .text("occurrence_key"),
        .text("account_id"),
        .text("category_id"),
        // Imports start unreconciled; manual entries are reconciled at once.
        .integer("is_reconciled"),
        .text("import_fingerprint"),
        .text("transfer_peer_id"),
        .text("created_at"),
        .text("updated_at"),
    ])

    /// How to read a bank's CSV file, saved per household. `mapping` is JSON.
    static let importProfiles = Table(name: "import_profiles", columns: [
        .text("household_id"),
        .text("name"),
        .text("header_signature"),
        .text("mapping"),
        .text("account_id"),
        .text("created_at"),
        .text("updated_at"),
    ])

    static let budgets = Table(name: "budgets", columns: [
        .text("household_id"),
        .text("name"),
        .integer("start_year"),
        .integer("start_month"),
        .integer("end_year"),
        .integer("end_month"),
        .integer("repeats_monthly"),
        .integer("total_limit_minor_units"),
        .text("color_hex"),
        .integer("is_active"),
        .text("created_at"),
        .text("updated_at"),
    ])

    static let budgetLimits = Table(name: "budget_limits", columns: [
        .text("household_id"),
        .text("budget_id"),
        .text("category_id"),
        .integer("limit_minor_units"),
        .integer("sort_index"),
        .text("created_at"),
        .text("updated_at"),
    ])

    /// Envelope amounts: a `start` sets what is in an envelope on `as_of`
    /// (a `yyyy-MM-dd` day); an `adjust` adds or takes out money. A move is two
    /// adjustments sharing a `move_id`.
    static let envelopeEntries = Table(name: "envelope_entries", columns: [
        .text("household_id"),
        .text("category_id"),
        .text("kind"),
        .integer("amount_minor_units"),
        .text("as_of"),
        .text("move_id"),
        .text("note"),
        .text("occurred_at"),
        .text("created_by"),
        .text("created_at"),
        .text("updated_at"),
    ])

    /// Local only, never synced: changes the server refused to accept. Kept so
    /// a rejected edit is never silently lost; the app reports them.
    static let uploadRejections = Table(name: "upload_rejections", columns: [
        .text("table_name"),
        .text("operation"),
        .text("row_id"),
        .text("data"),
        .text("error"),
        .text("created_at"),
    ], localOnly: true)

    static let schema = Schema(tables: [
        households, accounts, categories, recurringRules, transactions, budgets, budgetLimits, importProfiles,
        envelopeEntries, uploadRejections,
    ])
}
