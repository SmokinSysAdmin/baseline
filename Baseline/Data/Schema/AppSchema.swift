import Foundation
import SwiftData

/// Version 1 of the Baseline persistence schema.
///
/// ## Why a `VersionedSchema` from day one
/// Nothing in v1 needs migration, but adopting `VersionedSchema` before
/// shipping is nearly free and skipping it is not: a container built from a
/// bare model list has no recorded version identifier, so the first time a
/// real migration is needed there is no "from" version to migrate away from,
/// and the fallbacks are all bad (ship a destructive reset, or ship a
/// heuristic that guesses at the installed base's shape). Declaring
/// `SchemaV1` now means Phase 2 only ever *appends* — a `SchemaV2`, and a
/// stage between the two.
///
/// ## Why the models are declared top level, not nested in this enum
/// Apple's migration sample code nests each entity inside its version enum
/// (`SchemaV1.AccountRecord`), and that is genuinely required in exactly one
/// situation: when two *different definitions of the same entity* must coexist
/// in one compilation unit, which is what a `.custom` migration stage needs
/// so its handler can read old-shaped objects and write new-shaped ones.
///
/// That situation does not exist yet, and nesting pre-emptively costs
/// something real: every reference in the app becomes
/// `SchemaV1.AccountRecord`, and the day `SchemaV2` arrives every one of
/// those references has to be rewritten to `SchemaV2.AccountRecord` — a
/// sprawling rename through repositories, mapping, views and tests, at
/// exactly the moment attention should be on the migration itself. Keeping
/// the type names stable and unqualified means a future additive version
/// touches only this directory.
///
/// When a destructive change eventually forces a `.custom` stage, the fix is
/// local: nest the *old* entity definition under `SchemaV1` at that point
/// (`SchemaV1.AccountRecord`), which is only referenced by the migration
/// handler, and leave the current definitions where the rest of the app can
/// see them.
enum SchemaV1: VersionedSchema {
    /// The version identifier recorded in the store.
    ///
    /// Declared as a computed `static var` because that is what
    /// `VersionedSchema` requires; a stored `static let` of the same name
    /// also satisfies the requirement, but the computed form matches Apple's
    /// documented shape exactly and avoids any question about static
    /// initialization order.
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    /// Every entity in v1.
    ///
    /// The order is irrelevant to SwiftData but is kept parent-before-child
    /// for readability. Every model listed here must be reachable from this
    /// list — a `@Model` type referenced by a relationship but omitted from
    /// the schema is a runtime failure, not a compile error.
    static var models: [any PersistentModel.Type] {
        [AccountRecord.self, CategoryRecord.self, TransactionRecord.self,
         BudgetRecord.self, BudgetLimitRecord.self, RecurringRuleRecord.self]
    }
}
