import Foundation
import SwiftData

/// The migration plan for the Baseline store.
///
/// v1 is the only schema, so there is exactly one entry in `schemas` and
/// `stages` is empty. The plan is nonetheless wired into
/// `ModelContainerFactory` from the very first build, because retrofitting a
/// migration plan onto a store that was created without one is strictly
/// harder than appending to a plan that was always there.
///
/// ## Phase 2 policy
/// **Lightweight (automatic) — no stage needed.** SwiftData infers these on
/// its own, and they cover the large majority of ordinary schema evolution:
///
/// * adding a new `@Model` type (and adding it to the new version's `models`),
/// * adding a new optional property,
/// * adding a new non-optional property **that has a default value** — which
///   is precisely why every stored property in `Baseline/Data/Models` already
///   carries one,
/// * adding or removing an index or a `.transformable` hash modifier.
///
/// For any of those: add `SchemaV2`, append it to `schemas`, and leave
/// `stages` empty. No stage, no handler, no risk to the installed base.
///
/// **Destructive — requires an explicit stage.** Renaming a property without
/// `originalName:`, changing a property's type, splitting or merging
/// entities, deleting a property whose data must be preserved elsewhere, or
/// adding a non-optional property with no sensible default. Each of these
/// needs `SchemaV2` plus a `MigrationStage.custom(...)` appended to `stages`,
/// with `willMigrate`/`didMigrate` handlers that read the old shape and write
/// the new one.
///
/// At that point — and **only** at that point — the old entity definitions
/// get nested under their version enum (`SchemaV1.AccountRecord`) so both
/// shapes can coexist in one compilation unit for the handler to work
/// against. See `AppSchema.swift` for why that nesting is deliberately
/// deferred until it is actually required.
///
/// **Invariants for any future version.** Two rules must survive every
/// migration, because breaking either forces a second migration across the
/// whole installed base to undo: no `@Attribute(.unique)` anywhere, and no
/// `.deny` delete rule anywhere. Both are CloudKit-incompatible, and
/// enabling sync must remain a decision, not a rewrite. Non-optional
/// to-many relationships are barred for the same reason.
enum BaselineMigrationPlan: SchemaMigrationPlan {
    /// Every schema version this plan knows about, oldest first. Phase 2
    /// appends `SchemaV2.self`; it never reorders or removes an entry.
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }

    /// The ordered migrations between consecutive entries of `schemas`.
    /// Empty while v1 is the only version — and it stays empty for purely
    /// additive versions, which SwiftData migrates automatically.
    static var stages: [MigrationStage] { [] }
}
