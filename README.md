# Baseline

A personal budget and expense tracker for iOS, written from scratch in SwiftUI and
SwiftData. Everything you enter is stored on the device and nowhere else: there is
no server, no account to create, no sync, and no networking code anywhere in the
app.

This is the Phase 1 MVP.

> **Status: never compiled or run.** The Swift sources, tests and Xcode project in
> this repository were authored on Linux, where no Swift toolchain exists. No part
> of this app has been through a compiler yet. See
> [Status and honest caveats](#status-and-honest-caveats).

---

## Originality

Baseline shares *functional feature categories* with other budgeting apps —
budgets, categories, accounts, recurring transactions, analytics. That is where
the similarity stops and it is deliberate.

All code, UI layout, iconography, copywriting, colour choices, branding and assets
in this repository are original work. Nothing has been copied, decompiled,
disassembled, transcribed or otherwise derived from any other application.

---

## Features

Everything listed here is implemented in the source tree.

**Transactions.** Manual entry with a custom amount keypad, category, account,
date and note. A ledger grouped into day sections, a detail screen, and a filter
sheet covering accounts, categories, expense/income, an amount range, a date range
and free-text search.

**Categories.** A seeded default set (expense and income groups plus a reserved
"Uncategorized") that a user can extend, rename, recolour and re-icon. Deleting a
category that still has entries goes through an explicit reassignment sheet rather
than cascading.

**Accounts.** Multiple cash/card accounts, each with its own currency code, an
account detail screen that doubles as that account's ledger, and a guarded delete
flow.

**Budgets.** Monthly budgets with per-category limits, spent/remaining tracking,
meter bars and rings, a month stepper, and a summary card.

**Recurring rules.** A name, amount, cadence and next due date per rule, grouped
into overdue / due / upcoming. Posting is always an explicit tap — the Post button
writes a real ledger entry dated the day it was owed, and posting the same
occurrence twice is a no-op.

**Insights.** Income vs. expenses, a cashflow bar chart, and a spending-by-category
breakdown, over a week / month / year window that a stepper moves backwards and
forwards.

**Home dashboard.** Net worth per currency, an account stripe, upcoming recurring
items and recent activity, each row pushing onto the Home tab's own stack.

**App lock.** Face ID / Touch ID with device-passcode fallback
(`LAPolicy.deviceOwnerAuthentication`, not the biometrics-only policy), re-arming
on background, plus an opaque privacy cover drawn during the `.inactive` phase so
the app-switcher snapshot does not show balances.

**Privacy mask.** A "hide balances" toggle that replaces every amount on screen
with a shielded placeholder.

**Theming.** Light / dark / system, applied app-wide and immediately.

---

## Limitations

All of these are true of the current build and are stated here so nobody discovers
them the hard way.

- **No export and no import.** No CSV, no JSON, no share sheet, no backup file.
- **No iCloud sync.** The store is local to one device.
- **No way to move a ledger between devices** — a consequence of the two above.
- **The ledger is excluded from the iPhone's iCloud and Finder backups.** The
  SwiftData store lives in its own directory under Application Support and that
  directory is marked `isExcludedFromBackup` — the directory rather than the
  store file, because SQLite's `-wal`/`-shm` sidecars are deleted and recreated
  and would lose a per-file flag. The About screen says so. This is a deliberate
  owner decision and it has a hard cost: **this device holds the only copy.**
  With no export in Phase 1, a lost, stolen, wiped or replaced phone destroys the
  entire ledger, and restoring that phone from a backup will not bring it back.
  Export and this decision belong together — revisit both when export ships.
- **No multi-currency conversion.** Money is never summed across currencies.
  Totals are reported as one line per currency; there are no exchange rates.
- **No widgets, no notifications, no Siri Shortcuts.**
- **The privacy cover does not extend over a presented sheet.** The cover is a
  window-content overlay; a SwiftUI `.sheet` is hosted in a separate presentation
  container above it, so with a sheet open the cover renders underneath it and the
  app-switcher snapshot can still show the sheet's contents. Affects every sheet in
  the app. Deferred to Phase 2.

---

## Architecture

```
Baseline/
  Domain/        pure Swift value types — no SwiftUI, no SwiftData
  Data/          SwiftData records, schema, mappers, repositories, services, seeding
  DesignSystem/  tokens and components
  Features/      one folder per feature: views + view models
  App/           app shell, routing, dependency wiring
  Security/      app lock, lock screen, privacy cover
  Settings/      preference store
  Support/       small shared extensions and preview fixtures
  Resources/     asset catalog, privacy manifest
BaselineTests/   unit tests
Scripts/         offline Python validators (see "Developing on Linux")
```

**`Baseline/Domain`** — Foundation only. `Money` (exact integer minor units, never
`Double` or `Decimal`), `MoneyInputBuffer`, `MoneyFormatter`, `MonthKey`,
`DateRange`/`DateRangeFactory`, the domain enums, immutable `…Snapshot` structs,
the draft validators, `DeepLinkParser`, and every calculator: account balance,
budget progress, category breakdown, cashflow summary, transaction filter,
transaction grouper, recurrence scheduler. This layer has no UI and no persistence,
which is why it is where the unit tests live. A validator script enforces the
no-SwiftUI/no-SwiftData rule.

**`Baseline/Data`** — `@Model` record types, the versioned schema and migration
plan, `ModelContainerFactory` (degrades to an in-memory store with a banner rather
than trapping), mappers that turn records into domain snapshots, read-path
repositories behind protocols, write-path services, `RecordPredicates`, and
idempotent seeding of default categories and accounts.

**`Baseline/DesignSystem`** — three-layer tokens (`BrandHues` → `Palette` →
component use) plus `Spacing`, `Radius`, `Typography`, `Motion`, and the shared
components (`SurfaceCard`, `MeterBar`, `MeterRing`, `AmountKeypad`,
`ShieldedAmountLabel`, `EmptyStateView`, `ScopeSelector`, …). Dark-first, deep teal
primary with a warm amber accent, SF Symbols only, all of them routed through the
`IconCatalog` allowlist.

**`Baseline/Features`** — one folder per feature (Home, Transactions, Budgets,
Insights, Recurring, Accounts, Categories, Settings). Each screen is a SwiftUI view
paired with an `@Observable @MainActor` view model that does derivation only — the
view owns the `@Query`, the view model owns the arithmetic.

**`Baseline/App`** — `BaselineApp` (builds the `ModelContainer` exactly once, in
`init()`), `RootView`, `MainTabView`, `AppTab`, `AppRouter`, and `AppRoutes` (one
route enum per tab, so a stack cannot accept another tab's destinations).
`AppEnvironment` is the composition root: it assembles every repository and service
from one `ModelContext` and is injected with `.environment(_:)`.

**`Baseline/Security`** — `AppLockController` (the state machine),
`AppLockGate` (the scene-phase-driven wrapper), `LockScreenView`,
`PrivacyCoverView`, and the `BiometricAuthenticating` seam with a `LocalAuthenticator`
for the device and a `StubAuthenticator` for tests and previews.

**`Baseline/Settings`** — the `SettingsStore` protocol with a `UserDefaults`-backed
implementation for the app and an in-memory one for tests. (The settings *screens*
live in `Baseline/Features/Settings`.)

### Data flow

```
SwiftData store
      │  @Query (sorted on a stored primitive, no #Predicate)
      ▼
   View  ──  …Mapper.snapshots(from:)  ──▶  immutable domain snapshots
      │                                            │
      │ writes                                     ▼
      ▼                                     view model / calculators
  …Service ──▶ ModelContext.save()                 │
      ▲                                            ▼
      └────────────── @Query re-runs ◀──────── rendered figures
```

---

## Conventions

Each of these has a reason, and the reason is the point.

- **`#Predicate` appears only in `Baseline/Data/Schema/RecordPredicates.swift`.**
  Predicates are compiled into query expressions evaluated outside Swift, so
  constructs the compiler accepts can trap at runtime. Keeping the entire risky
  surface in one file means it can be reviewed as a unit. The permitted vocabulary
  is documented at the top of that file and is deliberately tiny.
- **`@Query` sorts on stored primitives only.** A sort key that is a computed
  property or an enum bridge does not exist as far as the store is concerned.
- **Views map records to snapshots at the top of the file.** Nothing below the view
  layer holds a `@Model` object, so nothing below it can read a deleted one.
- **Routes and navigation paths carry identifiers, never model objects.** A path is
  state and outlives the screen; a `UUID` cannot go stale, a deleted `@Model` can,
  and reading one traps.
- **Money is never summed across currencies.** Totals are per currency, one line
  each. There is no conversion in Phase 1.
- **Every SF Symbol goes through `IconCatalog`.** An invalid symbol name is not a
  build error — it renders as an empty rectangle at runtime, which is undetectable
  in a project with no simulator. The allowlist contains only symbols that shipped
  in iOS 13–16, safe on the iOS 18 deployment target.
- **No type may be named exactly `Section`, `Category` or `Transaction`.** All three
  collide with SwiftUI/SwiftData/StoreKit types, and the resulting shadowing errors
  are far harder to read than a prefixed name is to type.
- **Files: 200–400 lines typical, 800 hard maximum.** Enforced by
  `Scripts/audit_filesizes.py` — over 400 warns, over 800 fails.

---

## Developing on Linux

This repository is developed on Linux (WSL2) with no Mac. There is no Xcode, no
`xcodebuild`, no Swift toolchain and no iOS Simulator available locally, and there
is no SPM manifest, Podfile or Makefile to substitute for one. **You cannot build
or run this app locally.** What you can do is edit the sources and run the offline
validators:

```bash
python3 Scripts/validate_all.py
```

Pure Python, no third-party dependencies. It checks:

| Check | What it catches |
| --- | --- |
| `validate_pbxproj.py` | a malformed or inconsistent `project.pbxproj` |
| `validate_scheme.py` | a missing or broken shared `Baseline.xcscheme` |
| `check_layering.py` | SwiftUI/SwiftData/UIKit imports in `Domain/`, and banned type names |
| `audit_filesizes.py` | files over the 400-line warning / 800-line failure thresholds |
| resource checks | asset-catalog shape, privacy manifest, workspace, `.gitignore`, JSON/XML parse errors |

Run it before every commit. It is the only local check there is, and it is
explicitly *not* a compiler — it cannot tell you whether the Swift compiles.

**The macOS GitHub Actions runners are the only place this project is ever built or
tested.** Treat CI as the compiler you do not have.

---

## CI

`.github/workflows/ci.yml` runs on every push and PR to `main`, and on manual
dispatch:

1. **`validate`** (ubuntu-latest) — runs `Scripts/validate_all.py`. Cheap, and it
   gates the expensive job so a corrupt project file never burns macOS minutes.
2. **`build-test`** (macos-15) — pins Xcode to `latest-stable`, resolves an
   available iPhone simulator by UDID rather than hardcoding a device name, builds
   Debug for the simulator with signing disabled, runs the unit tests with coverage,
   writes a coverage summary to the run page, and uploads the `.xcresult` bundle as
   an artifact on success and failure alike. That bundle is the only way to
   post-mortem a failure that cannot be reproduced on Linux.

---

## TestFlight

`.github/workflows/testflight.yml` is a complete delivery pipeline — archive,
export, validate, upload — built on `xcodebuild` plus an App Store Connect API key.
Signing assets are fetched on the runner via `-allowProvisioningUpdates`, so **no
certificate, `.p12` or provisioning profile is stored in this repository**. There is
no Fastlane and no `match` signing repo.

It is normally run from the Actions tab via **workflow_dispatch**, which offers a
`dry_run` input that archives, exports and validates without uploading. It also
triggers on `v*` tags as a convenience. Until all four secrets below exist it is a
graceful no-op: it prints exactly what is missing to the run summary and exits
successfully rather than failing red on a fresh clone.

The comment block at the top of that workflow file is the source of truth for
everything below.

### Repository secrets — exactly four

*Settings → Secrets and variables → Actions → New repository secret*

| Secret | Where to get it |
| --- | --- |
| `APP_STORE_CONNECT_KEY_ID` | The 10-character Key ID. App Store Connect → Users and Access → Integrations → App Store Connect API → **Team Keys**. |
| `APP_STORE_CONNECT_ISSUER_ID` | The **Issuer ID** UUID shown above the key table on that same page. One per team. |
| `APP_STORE_CONNECT_PRIVATE_KEY` | The full contents of `AuthKey_<KEY_ID>.p8`, including the `-----BEGIN PRIVATE KEY-----` / `-----END PRIVATE KEY-----` lines. Pasted as multi-line text. |
| `DEVELOPMENT_TEAM` | Your 10-character Team ID. developer.apple.com → Account → Membership details → Team ID. |

Optionally, the repository *variable* `IOS_BUNDLE_ID` overrides the bundle
identifier at archive time — but fixing it in the project is better.

### One-time manual prerequisites

These are outside CI and nobody else can do them for you.

1. **A paid Apple Developer Program membership.** TestFlight is not available on a
   free account.
2. **An App Store Connect API key with the Admin role.** Create it on the Team
   Keys page. App Manager is not enough: the export step uses cloud-managed
   signing, which fails with "Cloud signing permission error" on any other role. **The `.p8` file downloads exactly once** — if you lose it, revoke the
   key and create a new one.
3. **Set `PRODUCT_BUNDLE_IDENTIFIER`.** *Done:* it is
   `com.unsecureconnection.baseline` (tests: `com.unsecureconnection.baseline.tests`),
   registered as an App ID at developer.apple.com, with the matching App Store
   Connect app record **Baseline_BK**.
4. **Add a 1024×1024 marketing icon.** *Done:*
   `Baseline/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`, an opaque
   1024×1024 PNG. `Scripts/validate_all.py` fails if it goes missing, changes size
   or gains transparency.

`DEVELOPMENT_TEAM` is deliberately unset in the committed project; the archive step
injects it from the secret, and `ExportOptions.plist` is generated at runtime so the
team ID never lands in the repo.

---

## Status and honest caveats

Phase 1 is feature-complete **on paper**. Every screen is written, every tab is
wired to a real view, the tests are written — and none of it has ever been through
a compiler, because the machine it was written on has no Swift toolchain.

**The next milestone is the first macOS CI run, and it should be expected to surface
compile errors.** Until that run is green, treat every claim in this README about
runtime behaviour as *intended* behaviour.

Three navigation destinations still render a placeholder, because the screens behind
them do not exist: `LedgerRoute.categoryLedger`, `InsightsRoute.categoryDetail`, and
`SettingsRoute.data` (deliberately unlinked — nothing in the app exports, imports or
resets anything).

There is no `LICENSE` file in this repository.

### Out of scope for Phase 1

Receipt scanning, PDF import, voice input, screenshot capture, widgets, Siri
Shortcuts, Apple Pay automation, iCloud/Drive backup, CSV import/export,
localization, and multi-currency conversion.

---

## Project notes

`CLAUDE.md` in the repository root carries the working context: environment
constraints, the current build status, open decisions, and how to resume work.
