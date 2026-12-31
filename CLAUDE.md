# Baseline — Project Notes

## What this is

An original, from-scratch SwiftUI budget/expense-tracker iOS app called **Baseline**. It was scoped to have the same *functional* feature categories as a competitor App Store app ("Quanto") that the user researched for inspiration, but with entirely original code, UI, branding, and assets — nothing copied, decompiled, or derived from Quanto. See `App_store_link.txt` for the reference link (kept only as the original feature-inspiration pointer, not something to scrape/build from).

**Hard constraint carried through this whole project: never copy Quanto's (or any other app's) UI layout, icons, illustrations, copywriting, or code.** Only shared functional feature *categories* (budgets, categories, recurring transactions, accounts, analytics) are intentionally similar.

## Branding

- Name: **Baseline**
- Visual direction: original dark-first design system, deep teal primary + warm amber accent, SF Symbols iconography, native SwiftUI look (see `Baseline/DesignSystem/`)

## Environment constraints (important)

- Dev machine is **Linux (WSL2), not macOS**. There is no local Xcode, `xcodebuild`, iOS Simulator, or Swift/iOS toolchain available in this working environment.
- All Swift source, tests, and the `.xcodeproj` structure were written as plain text — that part doesn't need macOS.
- **Tests have NOT been executed locally** (can't be, on Linux). They were written carefully and reviewed, but are unverified by an actual test run. Real verification happens via GitHub Actions on macOS runners (see CI section below).
- Building/running the app also requires a Mac or macOS CI — the user does not have a Mac and plans to build/distribute entirely via GitHub Actions + TestFlight, the same pattern used by the open-source Loop (LoopKit) diabetes-management app: fork/build in the cloud, no local Mac needed, ship straight to TestFlight.

## Scope: Phase 1 MVP (in progress)

Explicitly in scope for this build:
- Manual transaction entry (amount, category, account, date, note)
- Categories (default set + user-created)
- Accounts (cash/card, multiple accounts, combined balance view)
- Budgets: monthly, per-category limits, remaining-balance tracking
- Recurring transactions (name, amount, cadence, next due date)
- Analytics/Insights: spending-by-category, income vs. expenses, date-range filtering
- Local persistence only (SwiftData), no cloud/backend
- Basic Face ID app-lock (LocalAuthentication)

Explicitly OUT of scope for Phase 1 (deferred to a backlog, not yet written up in a dedicated doc — ask the planner agent to produce that backlog doc if it doesn't exist yet):
AI receipt scanning, PDF import, voice input, screenshot capture, widgets, Siri Shortcuts, Apple Pay automation, iCloud/Drive backup, CSV import/export, multi-language localization, multi-currency conversion.

## Current build status

> Superseded in part by the dated session log at the bottom of this file — read that too. This section is the standing summary; that one records how it got here.

Built via an `orchestrator` agent delegating to `planner`, `architect`, `tdd-guide`, `code-reviewer`, `security-reviewer`, `doc-updater`. Work has been repeatedly interrupted by Claude session/rate limits (a recurring theme — expect this again; see "Resuming" below).

**28 commits on `main`, working tree clean.** Committed: Money/domain value types, date-range handling, dark-first design system tokens + components, domain snapshots, `RecurrenceScheduler`, all calculators (budget progress, account balance, category breakdown, cashflow, transaction filter/grouper), SwiftData schema + records + repositories + services + seeding, draft validators, `DeepLinkParser`, biometric authenticator abstraction + settings store, app-lock state machine/gate/lock screen/privacy cover, app shell + typed navigation, Transactions feature (list/detail/editor/filter), Accounts + Categories features (list/editor/delete flows), Budgets feature (list/detail/editor), Insights feature (charts/breakdown), Recurring feature (list/editor + view model), the Home dashboard (`HomeView` + `HomeViewModel` + `NetWorthCard`/`AccountStripe`/`HomeRowGroup`), the whole Settings feature UI (`SettingsView`, `PrivacySettingsView`, `AboutView` + their view models and row components), and the tab-shell wiring that makes all of it reachable.

**Phase 1 is feature-complete on paper and has never been compiled or run.** The next milestone is the first macOS CI run, which should be expected to surface compile errors.

**Workflows:** `.github/workflows/ci.yml` runs the offline Python validators on Linux and then builds + tests on macOS runners. `.github/workflows/testflight.yml` is **not** inert scaffolding — it is a complete archive/export/validate/upload pipeline built on `xcodebuild` + an App Store Connect API key, which no-ops gracefully with an explanation until four repository secrets exist. No Fastlane, no `match`. See the open decision in the session log below.

**Known gaps / not yet started:**
- No `CategoryLedgerView` (one category's entries) and no per-category Insights drill-down; `LedgerRoute.categoryLedger`, `InsightsRoute.categoryDetail` and `SettingsRoute.data` still render `RoutePlaceholderView`. `SettingsRoute.data` is deliberately unlinked — nothing exports, imports or resets.
- The privacy cover does not extend over a presented sheet (deferred to Phase 2; copy reworded to be honest about it).
- The four TestFlight secrets, a non-placeholder bundle identifier, and a 1024x1024 app icon are all still unprovisioned — see README.md.
- The old "3 decisions + 1 hard finding" thread the planner flagged during the initial build was never delivered across the rate-limit interruptions. Treat it as moot: the code-reviewer and security-reviewer passes have since run, and the decisions that actually matter are written up in the session log below.

## Resuming in a new window

1. `cd /home/bklassen/projects/quanto_dupe && git log --oneline && git status --short` to see current state (it may have moved on since this was written).
2. Read `README.md` for the architecture tour, the project conventions, and the TestFlight provisioning checklist; read the dated session log at the bottom of this file for what is still outstanding.
3. Continue via the `orchestrator` agent (agent IDs don't carry over sessions — you'll spawn a fresh one). The next milestone is getting the first macOS CI run green; after that, the deferred review findings and the two owner decisions recorded in the session log.
4. Expect to hit Claude session rate limits repeatedly on long agent runs — this happened many times during the initial build (limits reset at various times, tracked in conversation history, not persisted anywhere else). Commit incrementally and keep sub-agent task scopes small to minimize lost work per interruption.
5. Remember: no local Xcode/build/test on this machine. All real verification happens through the GitHub Actions macOS runners once pushed.

## Git conventions

- Conventional commit format (`feat:`, `fix:`, `chore:`, `ci:`, etc.)
- **No AI attribution/co-author lines in commit messages** — user's global git-workflow config has this disabled for this project.
- Don't push to GitHub remotes without being asked — none has been configured yet.

---

## Session log — 2026-09-16

**Status at the end of this session: Phase 1 is feature-complete on paper and has never been compiled or run. The next milestone is the first macOS CI run, which should be expected to surface compile errors.** Working tree clean, 28 commits on `main`, `python3 Scripts/validate_all.py` passes (6 over-400-line warnings, nothing over 800).

### What landed

Ten commits, oldest first:

- `793e27d` recurring rule list and editor screens, `8769103` home dashboard view model, `396ca60` this file — the three files that were sitting uncommitted on disk at the end of the previous session, reviewed and committed.
- `f5e40c9` **Home dashboard screen**: `HomeView` plus `NetWorthCard`, `AccountStripe` and `HomeRowGroup`, with `HomeViewModelTests`. `HomeRoute` gained `.transactionDetail` and `.account` so the dashboard's rows push onto the Home tab's own stack rather than throwing the user into another tab.
- `9cd37a6` + `01e72fd` **the whole Settings feature UI**: `SettingsView`, `PrivacySettingsView`, `AboutView`, `SettingsViewModel`, `AppLockSettingsViewModel`, `WeekStartPreference`, `AppVersionInfo`, `AppAppearance+ColorScheme`, four row components (`SettingsRowChrome`, `SettingsRowLink`, `SettingsToggleRow`, `SettingsChoiceRow`) and three test files.
- `c00b602` **the app shell wiring — the significant one.** Before this commit all five tabs rendered `RoutePlaceholderView` at their root, which means every feature built over the entire project was unreachable from the running app. Every tab root and every navigation destination now resolves to its real view. `AppEnvironment` gained a shared `authenticator` (the same instance the lock gate authenticates through, so the settings screen's availability probe and the gate's real attempt cannot disagree) and an observable `appearance` mirror; `RootView` applies it via `.preferredColorScheme(_:)`, so the theme setting takes effect immediately rather than next launch.
  Three destinations remain placeholders because no view exists for them: `LedgerRoute.categoryLedger`, `InsightsRoute.categoryDetail`, and `SettingsRoute.data` (deliberately unlinked — no export/import/reset service exists, and a row opening a screen with no working controls is a bug report where an unlinked case is a to-do).
- `b9529ad`, `aaf2649`, `4c10945` **code-reviewer and security-reviewer fixes.** Zero CRITICAL. All three HIGH findings fixed, plus several MEDIUM/LOW: an app-lock bypass (a stale-phase guard let the lock never arm while the UI said it was on), a no-recovery lockout if the device passcode is removed, two overstated privacy claims in the About and Privacy copy, unassigned money missing from net worth, derived dates going stale on screens left open across midnight, and CI/secret hygiene.

Also written this session: **`README.md`** (there was none) — architecture tour, conventions with their reasons, the Linux-only development story, CI, and the TestFlight provisioning checklist.

### Known remaining work

Deferred review findings, not yet fixed — none of them are correctness bugs, and none of them are worth touching before the code compiles:

- `HomeView` recomputes derived lists several times per body pass: `hasUpcoming` and `hasRecentActivity` each re-derive a whole list just to test whether it is empty.
- `RecurringListView` derives its grouped list 5–8 times per body pass.
- `SettingsViewModel.appearanceIndex` is dead code **and a trap**: binding a control to it reintroduces the non-observable-theme bug that `c00b602` fixed. Delete it or document it loudly.
- `HomeViewModel.balance(for:)` is unused.
- `HomeRoute.label` and `BudgetsRoute.label` are now dead — every arm that used them resolves to a real view.
- `MainTabView.init`'s doc comment says "Nothing in this file reads it" about `lockController`, which it now forwards to both settings screens.
- Recurring rules with no linked category/account render the `IconCatalog` question-mark fallback badge.
- `hasMixedCurrencies` is derived from accounts only.

Feature gaps:

- The window-level privacy cover — so the app-switcher snapshot is covered while a sheet is open — is deferred to Phase 2. The current overlay renders underneath any presented sheet; the Privacy screen's copy has been reworded to say so rather than to overclaim.
- No `CategoryLedgerView` / per-category drill-down screen exists.
- Fastlane was **not** added. See the decision below.

### Decision the owner must make: TestFlight pipeline

Two viable routes, neither blocked, and this is a choice rather than a gap.

- **What exists today.** `.github/workflows/testflight.yml` is already a complete, working TestFlight pipeline: `xcodebuild archive` → `-exportArchive` → `altool --validate-app` → `altool --upload-app`, authenticated with an App Store Connect API key and using `-allowProvisioningUpdates` so Xcode fetches signing assets on the runner. It needs **four** repository secrets (`APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_PRIVATE_KEY`, `DEVELOPMENT_TEAM`) and no separate signing repository. It is a graceful no-op that explains what is missing until all four exist.
- **What the original plan called for.** A Fastlane + `match` pipeline modelled on LoopWorkspace, needing **six** secrets including a private certificates repo and `MATCH_PASSWORD`.

Both reach TestFlight without a Mac. The Fastlane route was not built because replacing a working pipeline with one that requires strictly more setup is only worth doing if the owner specifically wants `match`-managed signing (shared certificates across machines/people, or a pinned certificate rather than one Xcode manages). If that is not a requirement, the existing workflow is the shorter path.

### Decision the owner made: iCloud Backup — excluded

When this entry was first written the SwiftData store sat in Application Support with nothing setting `isExcludedFromBackup`, so the ledger was uploaded as part of the device backup, and the About copy was corrected to say exactly that. The owner has since answered the question: **exclude the store from backup.** That landed later the same day — see the session log at the bottom of this file for the implementation and for the CRITICAL bug the change exposed.

The cost was stated and accepted rather than discovered: Phase 1 has no export, so the device now holds the only copy of the ledger and a lost or broken phone destroys the user's entire financial history with no recovery path. Export is therefore no longer just a backlog item — it is the only recovery path this app will ever have, and it should be revisited together with this decision.

### Manual QA checklist for the first TestFlight build

Drawn from the review findings — these are the behaviours no test and no validator can check:

1. Open the transaction editor, background the app, foreground it. The lock screen must be up **and the editor must be gone**.
2. Open any sheet, then check the app-switcher snapshot. Expect the known gap (the cover renders underneath the sheet) — confirm the severity before deciding Phase 2 priority.
3. Change the theme in Settings. Every tab must repaint immediately, not next launch.
4. With the device passcode removed, confirm the app lock toggle is disabled with an explanation. Add a passcode mid-session, arm the lock, background the app — it must actually lock on the next background.
5. Confirm net worth includes unassigned money and shows one line per currency.

### Process note

The rate-limit interruption pattern continued through this session. Commits were kept small and frequent for exactly that reason, and that practice should continue.

---

## Session log — 2026-09-16 (later the same day)

**Status: unchanged in shape from the entry above — Phase 1 still has never been compiled or run, and the first macOS CI run is still the next milestone.** What changed is one owner decision and the code implementing it. Working tree clean, `python3 Scripts/validate_all.py` passes.

### The decision

The open question recorded above — whether to leave the SwiftData store inside the iPhone's backup — was answered by the owner: **exclude it.** The cost was stated and accepted up front: with no export in Phase 1 the device holds the only copy of the ledger, and a lost, stolen, wiped or replaced phone destroys the user's entire financial history with no recovery of any kind. Restoring the new phone from a backup will not bring it back. That promotes export from a backlog item to the only recovery path this app can ever have.

### What landed

- `Baseline/Data/Support/BackupExclusion.swift` (new) — sets `isExcludedFromBackup` through `URLResourceValues` and then **reads the value back**, throwing if the filesystem does not confirm it. A privacy claim the code cannot prove is worse than no claim. It reads before it writes, so from the second launch onwards it performs no write at all — the flag is persistent, and a failed rewrite would otherwise deny the user an intact, already-excluded ledger.
- `Baseline/Data/Schema/StoreLocation.swift` (new) — the store moved off SwiftData's default path into `Application Support/BaselineStore/`, and it is **the directory** that carries the flag. That is the crux of the design: `isExcludedFromBackup` is per-item, and SQLite's `-wal`/`-shm` sidecars are deleted and recreated across checkpoints, so per-file flags silently lapse; a directory flag also covers files SwiftData has not written yet. The type additionally excludes — never deletes — any `default.store` an earlier development build left at the old path.
- `ModelContainerFactory` — `makePersistentContainer()` now builds `ModelConfiguration(url:cloudKitDatabase: .none)` from that prepared URL, through an extracted `makeConfiguration(storeURL:)` so a test can assert it without opening a container. `.none` rather than the default `.automatic` so that adding an iCloud entitlement for some unrelated reason can never quietly start mirroring the ledger to CloudKit. **Failure policy:** if the directory cannot be created or the exclusion cannot be proven, it throws, which routes into the existing in-memory fallback. Either the store is on disk in a directory proven excluded, or there is no store on disk.
- `AboutView` — the honest-but-weak copy described in the entry above is now itself wrong, so it was rewritten to the stronger claim, with a sharper statement of the cost in the limitation card. Two words there are load-bearing and documented as such: "folder" rather than "file", and "Nothing you record" rather than "Nothing", because `Library/Preferences/<bundle>.plist` is still in the backup.
- `StorageUnavailableBanner` gained a cause and `BaselineApp` now logs the underlying error through `os.Logger`. The banner used to tell the user their saved data could not be opened, which would be false if the real cause was a backup-protection failure against a perfectly intact store.
- Four new test files under `BaselineTests/Persistence/`, 34 cases.

### The CRITICAL the review caught

A `code-reviewer` pass returned one CRITICAL, and it is the kind that only exists once the store is excluded. The seed stamp lives in `UserDefaults`, which **is** still in the device backup, while the store no longer is. So the ordinary "new phone restored from backup" path produces a restored stamp beside an absent store — and `DataSeeder.seedIfNeeded` checked the stamp first and returned early, seeding nothing. That user would have had no accounts, no categories, and permanently no `isSystem` fallback category, which is the destination `CategoryService.delete(_:reassigningTo:)` needs. `RootView` already had a doc comment naming this exact failure as exotic; the exclusion would have made it routine.

The store is now the authority: `seedIfNeeded` asks the store, and the stamp is written and repaired but can never suppress seeding. That ordering is only safe because a seeded store can never become empty — the seed inserts exactly one `isSystem` category and `CategoryService.delete` refuses to delete it. **If a future build ever makes the system category deletable, that guard must become a narrow repair that restores only the fallback category**, or a user who deliberately cleared their categories would find the whole catalogue back on the next launch.

Also from the same review: `BackupExclusion` reads before writing, the legacy-store sweep, `cloudKitDatabase: .none`, and tests that pin the error cases rather than only the happy path.

### Still unverified

Nothing here has been compiled or run — the same Linux constraint as always. On the first macOS CI run, two places where a compile failure is plausible, both one-line fixes:

1. `ModelConfiguration(url:cloudKitDatabase:)` — the overload and whether `.none` is spelled that way.
2. `ModelConfiguration.url` readable as a non-optional `URL` — used only by the two `ModelContainerFactoryTests` assertions, not by production code.

One behaviour cannot be checked from here at all: whether the `isExcludedFromBackupKey` read-back behaves on the **iOS Simulator**, which is what CI runs. If it does not, the app will sit in the in-memory fallback in every simulator session and it will look like a SwiftData bug rather than this. `BackupExclusionTests`/`StoreLocationTests` failing on the first run is the signal; a green run is the real verification.

Also unverifiable without hardware: device-to-device transfer (Quick Start) is built on the same backup payload and should honour the exclusion, but the About copy asserts it. Worth confirming on a real phone before that copy ships.

### Next step

Unchanged: get the first macOS CI run green. After that, the deferred review findings listed in the entry above, and the two owner decisions — the TestFlight pipeline choice, still open, and export, which this session's decision has just made the most valuable item in the Phase 2 backlog.

---

## Session log — 2026-12-06

**Status: Phase 1 is compiled, tested and on TestFlight.** Build `6` (version 1.0) was uploaded by `testflight.yml` run 47698597326. CI on macOS is green (Xcode 26.3, iOS 26.2 simulator). Repo: `github.com/SmokinSysAdmin/baseline` (private); `gh` is authenticated on this machine, so CI logs can be read directly.

### Owner decisions (supersede the open questions in the 2026-09-16 entries)

- **TestFlight pipeline:** the existing `xcodebuild` workflow, not Fastlane/`match`. Decision closed.
- **Bundle ID** `com.unsecureconnection.baseline`; App Store Connect record **Baseline_BK** (home-screen name stays "Baseline"). Team ID `YD4T283U6C`.
- **Target architecture for Phase 2:** Supabase + Supabase Auth (Apple, Google, email), offline-first iOS with sync (PowerSync proposed, not yet confirmed), a web UI at `unsecureconnection.com`, family-only, **shared household** ledger. This reverses the "local only" Phase 1 scope and largely moots the backup-exclusion decision. **The owner said not to start Phase 2 yet.**
- **Secrets:** never in chat. App Store Connect values live only in GitHub secrets; local values go in a gitignored `.env` (template `.env.example`) that `.claude/settings.json` denies Claude read access to.

### What the first macOS runs found

1. 17 `.gitkeep` files collided in the app bundle (synchronized folders copy resources flat). Removed; `validate_all.py` now flags duplicate resource names.
2. Test-only compile errors: optional `Double` in accuracy asserts, out-of-order `makeBudget` arguments.
3. On the iOS 26 simulator `resourceValues` returns empty instead of throwing for a missing file; `BackupExclusion.isExcluded` now checks reachability first.
4. Signing: archive is built `CODE_SIGNING_ALLOWED=NO` (a Development profile needs a registered device; the team has none) and the export step signs for `app-store-connect`. **The App Store Connect API key must have the Admin role** — App Manager fails with "Cloud signing permission error".
5. `altool` exits 0 on a rejected package; validate/upload steps now grep its output.
6. The supplied icon was 1026x1026 with a 2px border; cropped and padded to exactly 1024x1024 without resampling. The validator now requires an opaque 1024x1024 PNG.

### Known follow-ups (not blocking)

- Swift 6 warnings: `RecurringPostingService.swift:67` and `DataSeederTests.swift:63` (main-actor static referenced from a default argument); `ScopeSelector.swift:45` unused `insert` result.
- `actions/checkout@v4` / `upload-artifact@v4` run on deprecated Node 20.
- altool warns that from April 2027 uploads need the iOS 27 SDK (Xcode 27) — bump the runner image before then.
- README still describes the bundle ID as a placeholder (not edited without owner permission).
- The manual QA checklist in the 2026-09-16 entry has not been run yet.

---

## Manual QA results — 2026-12-07 (build 6, owner's iPhone)

1. Pass: with the lock on, background → foreground closes the open editor and shows the lock screen. (With the lock off the editor stays open, as designed.)
2. **Confirmed gap:** with a sheet open (e.g. new transaction), the app-switcher card shows what was typed. Tabs themselves are covered. This is the known window-level privacy-cover gap.
3. Pass: the theme change repaints every tab immediately.
4. Pass: Face ID lock works.
5. Pass: net worth includes unassigned money.

---

## Privacy cover over sheets — 2026-12-07

QA item 2 is fixed in code: `Baseline/Security/PrivacyShield.swift` shows `PrivacyCoverView` in its own `UIWindow` above `.alert` level on `UIScene.willDeactivateNotification` and hides it on `didActivateNotification`. `AppLockGate`'s overlay stays as a fallback. The Privacy screen copy now claims sheets are covered, so if the device retest fails, that copy must be reverted. CI is green, with 5 new `PrivacyShieldTests`. Shipped as TestFlight **build 7** (run 47823980676). **Awaiting the owner's device retest.** README lines 94–98 ("Known gap… does not extend over a presented sheet") are now stale; the owner has not yet approved editing them.

**Update, same day:** the owner confirmed on build 7 that the app-switcher card is covered with a sheet open. The README was revised with the owner's approval: status banner, app-lock description, the removed sheet-gap limitation, and the Status section.

---

## Session log — 2026-12-07: Phase 2 started

**Owner decisions:** official PowerSync with its own SQLite, not SwiftData. The app's storage layer will be rebuilt on it. It runs on the free PowerSync Cloud plan. The owner said to proceed with Phase 2.

**Cleanups done:** the Swift 6 warnings are fixed (`nonisolated static let` on `defaultBackfillLimit` and `seedVersionKey`; `ScopeSelector` traits). CI uses `actions/checkout@v6` and `upload-artifact@v6` (Node 24). CI now has no warnings. The untracked `baseline_icon.png` is still in the repo root. Deleting it was blocked by the permission classifier, so the owner must delete it.

**Step 1 (server) done and green:**
- `supabase/migrations/20261207000000_household_ledger.sql` defines the tables:
  - Households, members, and invites. Invites are 12-hex-char codes, single-use, and expire after 7 days.
  - Six ledger tables with snake_case mirrors of the SwiftData fields.
- RLS limits every row to `private.is_household_member(household_id)`.
- Composite `(household_id, id)` foreign keys stop rows referencing another household's rows. They use `ON DELETE SET NULL (col)`.
- `create_household()` seeds the starter categories and the Cash account server-side.
- The partial unique index `(household_id, occurrence_key)` is a backstop. **The app must derive recurring transaction ids deterministically** (UUIDv5 of rule id + occurrence key), so that two offline phones upload the same row.
- The publication `powersync` is part of the migration. The replication role is not, because it has a password.
- `supabase/tests/household_ledger_test.sql` holds 24 pgTAP tests. The `.github/workflows/database.yml` workflow runs `supabase db start`, `supabase test db`, and `supabase db lint`.
- `powersync/sync-config.yaml` has the Sync Streams, edition 3. It has not been validated against a live instance yet; the dashboard validates it on deploy.

**Next steps:**
- **Step 2 (owner):** create the Supabase project and the PowerSync instance.
- **Step 3:** the iOS rebuild on the PowerSync Swift SDK, with GRDB as the officially supported ORM option. It also needs:
  - Sign-in with Apple, Google, and email.
  - A one-time import of the existing on-device SwiftData ledger.
- **Step 4:** a web app at unsecureconnection.com, online-only against Supabase.

---

## Session log — 2026-12-07 (later): the app runs on the synced ledger

This work is on branch **`phase2-sync`**, draft PR #1. `main` still holds the TestFlight build 7 app.

**Owner setup done:**
- Supabase project `pdkoprnfiswltcipdwik`, migration pushed with `npx supabase@3.5.0 db push --remote`. CLI 3.x targets the local stack unless given `--remote`.
- PowerSync Cloud instance `6b16c3b6819a635a44fde0d6`. Connection, Supabase auth and sync streams are deployed.
- Apple and Google sign-in are enabled in Supabase, and the App ID has the Sign in with Apple capability.
- Email sign-in is **off** (`BackendConfig.emailSignInEnabled`). Supabase's built-in SMTP only reaches org members and its templates are locked. It needs custom SMTP (Resend proposed), planned together with the website's DNS work.

**App architecture now:**
- `AppSession` handles sign-in, the household and the open `LedgerContext`.
- `LedgerStore` holds in-memory snapshots fed by PowerSync `watch`.
- Repositories read from the store, synchronously.
- `Data/Services/*` are async services writing through `LedgerWriter`, with one PowerSync write transaction each.
- `LedgerUploader` sends changes through PostgREST. Permanent refusals (22xxx, 23xxx, 42501) go to the local-only `upload_rejections` table, never discarded.
- Recurring postings use UUIDv5 ids derived from household and occurrence key.
- `LegacyLedgerImporter` offers to import the pre-sync SwiftData ledger once, after the first sync. It maps starter categories and accounts by name and kind, and never modifies the old store.
- The SwiftData models, schema, `StoreLocation` and `BackupExclusion` remain only for that import.

**Signing:** the TestFlight archive is ad-hoc signed with `Baseline.entitlements` after the unsigned archive. Otherwise the export drops Sign in with Apple. A workflow step fails the run if the exported app lacks the entitlement. A dry run on the branch confirmed it passes, and Apple validated the build.

**Privacy:** the About copy and `PrivacyInfo.xcprivacy` now declare email, name, user ID and financial info. These are linked to the user, used for app functionality only, and never for tracking. `validate_all.py` enforces exactly that set.

**Still to do before merging:**
- Code and security review findings.
- Device test of sign-in, household create/join, the import, and offline behaviour.
- The owner must add `baseline://auth-callback` to Supabase → Authentication → URL Configuration → Redirect URLs, or Google sign-in cannot return to the app.
- Afterwards: the website (step 4), custom SMTP, and the README's description of the app, which still says local-only and needs the owner's permission to edit.

**Update, same day: reviews done.**
- The code review and the security review found no CRITICAL issues. Their HIGH and MEDIUM findings are fixed:
  - The app fixes are in commit "fix: address the Phase 2 code and security review findings".
  - The server fixes are in migration `20261208000000_harden_households.sql`, which I applied to production with `db push --remote --yes`. It covers owner-only `create_invite`, a throttle on wrong codes (accept returns NULL for an invalid code), `leave_household` and `remove_member`, a cap of 3 households per user, immutable household provenance, and an optional sign-up allow-list hook. The hook is **not enabled** yet; that is done in the Dashboard under Auth Hooks.
  - Database tests: 36, all passing.
- Not done (MEDIUM/LOW):
  - Upload batching. Uploads are one request per operation and not atomic per transaction.
  - Tombstones for deleted recurring postings, which another phone can re-post.
  - Name-matching legacy budgets and rules across two importing phones.
  - A no-unique `(budget_id, category_id)` constraint.
  - A sync indicator.
- TestFlight **build 10** was uploaded from `phase2-sync`. It is the first synced build, and the owner's device test is pending. The build numbers jumped because dry runs consume run numbers.

**Update: first-run onboarding (build 11).**
- Owner request: a friendly first run. That means a skippable tutorial, then choosing currency, opening balances and categories before using the app.
- Built in `Baseline/Features/Onboarding/` (`FirstRunView`, `SetupSteps`, `FirstRunSetupModel`, `StarterCatalog`), with `HouseholdSetupService` writing all choices in one transaction.
- The tutorial can be replayed from Settings.
- "Setup finished" means the household has at least one account. `SignedInRoot` waits for the first sync, then checks.
- Joiners see only the tutorial.
- Migration `20261209000000_household_setup_choices.sql` gives `create_household` a `seed_defaults` flag, defaulting to true for older builds. The app passes false, so the server seeds only Uncategorized. It is applied to production.
- 39 database tests pass. CI is green. TestFlight **build 11** is uploaded from `phase2-sync` and supersedes build 10 for testing.

**Update: erase and delete account (build 12).**
- Settings → Danger zone has two options:
  - **Erase household data**: visible to the household creator. The server enforces owner-only. The user must type the household name. It calls `erase_household`, which keeps the household, its members and Uncategorized, so setup and the tutorial rerun.
  - **Delete my account**: the user must type DELETE. It calls the Edge Function `supabase/functions/delete-account`, deployed with `--no-verify-jwt` because the function verifies the token itself through `auth.getUser`. The function calls `delete_owned_households`, which only service_role can execute, then `auth.admin.deleteUser`.
- Owner decision: deleting an account deletes the households that person **created**. Households they only joined keep their data.
- Migration `20261210000000` is applied, and 48 database tests pass.
- Follow-up, required by Apple once the app is on the App Store: revoke the Sign in with Apple token on account deletion. That needs a Sign in with Apple key stored as a function secret.

**Update: guided tour (build 13).**
- The interactive tour lives in `Baseline/Features/Tour/`. `TourController` holds the steps and logic. `TourOverlay` draws the dim, the cut-out and a callout card with a pointer, dots and an arrow.
- Controls report where they are on screen via `tourTarget(_:)`, which uses `onGeometryChange` and writes into `TourController.targetFrames`. Preference keys don't cross `TabView`/`NavigationStack`.
- The tour runs after first-run setup and after the legacy import offer.
- It has the user record a real first entry in the real editor, which shows a hint while the tour is in its editing phase. At the end it offers "Delete it, it was a test".
- Completion is stored per user per phone. The tour can be replayed from Settings → Take the guided tour. Erase and delete-account reset the tutorial and tour flags.
- The repo was made **public** on 2026-12-07 after private-repo macOS Actions minutes ran out. I checked the history and no secrets have ever been committed.
- A GitHub Actions outage that day delayed CI. When the arm64 queue is congested, `macos-15-intel` is the fallback.

---

## Session log — 2026-12-08: the website, stage 1

**Owner decisions:**
- The website gets **full parity** with the app, **plus CSV import** from any bank into chosen accounts. That import is web-only at first.
- Hosting is on Cloudflare. The domain is registered at Squarespace, but its DNS is already on Cloudflare. It used to point at an empty GitHub Pages site.
- Sign-in is Apple and Google from day one. Email waits for custom SMTP.

**Stage 1 (pushed to `phase2-sync`, Web CI green):**
- `web/` is a Vite + React + TypeScript single-page app using supabase-js (PKCE OAuth), TanStack Query and React Router.
- It works online only. The whole ledger is loaded per household and refreshed on focus and every 30 seconds.
- `web/src/domain/` ports the app's calculators, with 30 tests that run in both UTC and America/Chicago.
- **Recurring postings must match the phones exactly:**
  - The occurrence key is `<RULE UUID IN UPPER CASE>#<index>`, because Swift's `uuidString` is upper case.
  - The id is UUIDv5 of `<household lower>|<key>`, with namespace `6C1B2D84-…9D13`.
  - Both are checked against an independent Python value.
- Read-only screens: Home, Ledger (with filters and an entry detail page), Budgets, Insights (with a validated colour-blind-safe chart), and Settings (theme, week start, household switcher, sign out).
- SF Symbol names are mapped to Lucide icons in `src/lib/icons.tsx`.
- Deployment: `web/wrangler.jsonc` is a static-assets Worker with single-page-app fallback. `web/public/_headers` holds a strict CSP plus HSTS.

**Owner setup needed:**
- Supabase redirect URLs.
- A Cloudflare Git-connected deploy with root `web`. It must replace the old GitHub Pages DNS record.
- An Apple Services ID and a Sign in with Apple key. **The Apple OAuth client secret expires every 6 months**, so it needs renewing around 2027-06.

**Next:** stage 2, writes for full parity. Then stage 3, CSV import, which needs a migration adding an import fingerprint to transactions plus saved bank mappings. Then stage 4, review and launch.

**Update, same day:** the owner chose **`baseline.unsecureconnection.com`** as the website's address, not the bare domain. The bare domain still serves a GitHub Pages 404 from an unidentified Cloudflare setting, and it's left untouched. The Cloudflare project is `baseline-web`, built from `phase2-sync` with the `web` path; its first build succeeded. Supabase needs the redirect URL `https://baseline.unsecureconnection.com/**`.

**Update, same day: stage 2 is live.** The website can now add, edit and delete everything the app can (`67218e6`). Migration `20261211000000_atomic_web_writes.sql` is applied to production: four SECURITY INVOKER functions (`complete_household_setup`, `delete_account_moving`, `delete_category_moving`, `save_budget`) and a unique `(budget_id, category_id)` on `budget_limits`. Run `db push` from the repo root: run from another folder, the CLI sees the applied migrations as unknown and suggests a `migration repair` that must **not** be run. TestFlight build 15 fixes the settings confirmations that closed straight after opening. Next: the owner tests the website's writes, then stage 3, CSV import.

**Update, 2026-12-10:**
- **Amounts:** every amount in the app is typed through one control, `AmountField` (the decimal number pad), read by `MoneyFieldText`: `755` is 755.00, `7.55` is 7.55. This is the owner's rule: every number entry must behave the same in every screen, and the same as on the website. `AmountKeypad` and `MoneyInputBuffer`, which filled in from the right like a cash machine, are deleted.
- **Budgets:** budgets can be paused and resumed in the app (Manage → Pause budget; Resume from the Paused section) and on the website (a Pause button on each card, and a Paused section).
- **Recurring on the website:** the next due date is now worked out from the start date and occurrence index, as the phones do. The stored `next_due_date` is only a cache and can be out of date.
- **Households:** owner decision: anyone signed in may create a household, in the app or on the website. The sign-up allow-list stays off for now.
- TestFlight **build 17** has all of this.

---

## Handoff for the next session — 2026-12-10

Read this section first. It sums up where everything stands. The dated entries above give the detail.

### Where things are

- **Branch `phase2-sync`** (draft PR #1 into `main`) holds all Phase 2 work: the synced iOS app, the Supabase backend, and the website. `main` still has the Phase 1 local-only app. The working tree is clean, apart from the untracked `baseline_icon.png`, which the owner should delete.
- **iOS:** the latest is TestFlight **build 17**, uploaded from `phase2-sync`. CI on macOS is green.
- **Website:** live at **https://baseline.unsecureconnection.com**, at stage 2 (full read and write parity with the app). Cloudflare Workers project `baseline-web` builds `web/` from `phase2-sync` automatically on every push. Web CI runs lint, tests in two time zones, and the build.
- **Database:** Supabase project `pdkoprnfiswltcipdwik`. Every migration up to `20261211000000_atomic_web_writes.sql` is applied to production, and 68 pgTAP tests pass in CI. Edge Function `delete-account` is deployed.

### How to work in this repo

- **Commits and pushes:** conventional commits, with **no AI attribution or co-author lines**. Pushing to `phase2-sync` and running CI and TestFlight are authorized as part of Phase 2 work.
- **Pushing `phase2-sync` deploys the website**, so a web change that needs a new database function must wait until that migration is in production.
- **Applying migrations:** the owner runs this from the **repo root**:
  ```
  npx supabase@3.5.0 db push --remote --yes
  ```
  - The auto-mode classifier blocks Claude from running it, so ask the owner.
  - Run from another folder, the CLI suggests a `migration repair` command. **Never run that suggestion.**
- **Deploying the Edge Function:**
  ```
  npx supabase@3.5.0 functions deploy delete-account --project-ref pdkoprnfiswltcipdwik --no-verify-jwt --use-api --yes
  ```
- **TestFlight:**
  - Start an upload with `gh workflow run testflight.yml --ref phase2-sync`.
  - The build number is the run number.
  - When GitHub has no macOS machine free, a job can be cancelled after 15 minutes in the queue without running. **This is not a code failure.** Re-run it, or fall back to `macos-15-intel`.
  - Use `timeout` on any `gh run watch`.
- **Secrets:** never ask for secret values in chat.
  - Don't read `.env`, `*.p8` or `AuthKey_*`; deny rules enforce this.
  - The publishable Supabase key and the URLs are public by design.
  - The `sb_secret_` key, the DB password and the `powersync_role` password must never appear in chat or code.
- **Markdown files:** append only, unless the owner explicitly asks for an edit.
- **Owner preferences:**
  - Plain, non-technical summaries with concrete test steps.
  - Every amount entry must behave identically everywhere: `AmountField` + `MoneyFieldText`; `755` = 755.00.
  - The website and the app must show the same figures. `web/src/domain/` mirrors `Baseline/Domain`, and recurring posting ids must match the phones exactly (see the stage 1 entry).

### What the owner still has to do (setup)

- **Supabase → Authentication → URL Configuration → Redirect URLs:** add `https://baseline.unsecureconnection.com/**`, `http://localhost:5173/**` and `baseline://auth-callback`.
- **Apple sign-in on the website:**
  - Services ID: `com.unsecureconnection.baseline.web`.
  - Return URL: `https://pdkoprnfiswltcipdwik.supabase.co/auth/v1/callback`.
  - Client IDs in Supabase: `com.unsecureconnection.baseline,com.unsecureconnection.baseline.web`.
  - **The Apple client secret expires every 6 months; renew it around 2027-06.**
- **Sign-up allow-list:** optional, and **the owner said not now**. The table is `private.signup_allowlist` and the hook is `public.hook_signup_allowlist`; enable it under Auth Hooks.
- **The owner's friend:** created an empty household from an Android phone through the website. Row-level security keeps him out of the family's data. The owner was given read-only SQL listing every user and household. Nothing has been removed.

### Next work, in order

1. **Owner testing:**
   - Build 17: the amount fields everywhere, and budget pause/resume.
   - The stage 2 checklist on the website.
   - The recurring due date: the website should now match the app. If it doesn't, check that the computer and the phone use the same time zone.
2. **Stage 3: CSV import on the website** (owner request: "import any CSV from any financial institute" into chosen accounts).
   - Parse in the browser and auto-detect the columns.
   - Saved mappings per bank.
   - Duplicate detection via an import fingerprint. This needs a migration adding the column to `transactions`, plus the matching iOS schema change (`LedgerSchema`) so PowerSync keeps it.
   - Suggest categories.
3. **Stage 4:** code and security review of the website, then launch.
4. **Later:**
   - Merge `phase2-sync` into `main` and switch Cloudflare's production branch to `main`.
   - Custom SMTP (Resend), then turn on email sign-in (`BackendConfig.emailSignInEnabled`, `web/src/config.ts`).
   - Revoke the Apple token on account deletion; App Store review requires it.
   - Xcode 27 / the iOS 27 SDK before April 2027.
   - The README still describes the local-only app, and the owner hasn't approved editing it.
   - From the Phase 2 review: upload batching, tombstones for deleted recurring postings, and a sync indicator.

---

## Update — 2026-12-10: owner testing and setup done

The owner reports all of the following done:
- Build 17 tested: amount entry on every screen, and budget pause/resume.
- The website's stage 2 checklist passed, and the recurring next due date on the website matches the app.
- Supabase redirect URLs added (`https://baseline.unsecureconnection.com/**`, `http://localhost:5173/**`, `baseline://auth-callback`), and Apple sign-in for the website is set up.
- `baseline_icon.png` deleted; the working tree is clean.

**Next:** stage 3, CSV import on the website.

---

## Owner decisions — 2026-12-11: stage 3 scope

Stage 3 grew. Besides CSV transaction import, the owner wants: bulk categorising on the import review screen, a one-time setup import (accounts, categories, opening category balances) from a downloadable template, and split transactions. The owner will supply sample CSVs from 5 institutions; don't build the parser against guessed formats.

- **Budgeting model: zero-based envelopes with carry-over.** This is new and replaces the "monthly limit" idea at the core. Every dollar of income gets a job; a category's remaining balance carries over from month to month. The owner's spreadsheet splits each expense by each partner's share of household income, paid per biweekly paycheque (e.g. $100/month × 60% ÷ 2 per pay). "Opening category balance" means the money already sitting in each envelope at migration time.
- **Setup import lock:** a household may use the bulk setup import once, even after finishing first-run setup, as long as it never used it before. After one use it is locked (server-enforced). **Erase household data unlocks it.**
- **Categories:** a CSV transaction import may only use existing categories. The setup import may create categories.
- **No category suggestions yet:** categories are set by hand (bulk select helps).
- Plan first and wait for the owner's go-ahead before code.

**Further decisions, same day:**
- Envelopes **replace** the monthly-limit budgets.
- An overspent envelope's negative balance **carries over** until covered.
- Baseline works out each envelope's top-up from payroll. A reconciled payroll deposit triggers it, and each earner (owner and spouse) has a different allocation.
- **Reconciliation:** amounts only add to or subtract from envelopes once their line is reconciled.
- Order A (CSV import) → B (envelopes) → C (setup import) → D (splits) confirmed. **CSV import must also work on the phone**, not only the website.
- The owner's sample bank exports live in `/csv/` (gitignored, along with every `*.csv` outside `web/src/**/fixtures/`). They are real data: test fixtures must be synthetic copies of the format only. Institutions: RCU, ACU, Scotia Visa, RBC Visa, PC Financial.
- **Transfers:** add a Transfer type in step A (credit card payments, moves between own accounts); transfers never touch envelopes.
- **Manual entries** typed in the app or website are reconciled straight away; imported rows start unreconciled.

**Step A progress, same day:**
- Migration `20261212000000_bank_import.sql` is applied to production: transfer kinds, `is_reconciled`, `import_fingerprint`, `transfer_peer_id` and the `import_profiles` table.
- `import_profiles` was added to the sync streams. **PowerSync has two instances under the `baseline` project: `Production` (the live one) and an empty `Development`.** Always switch the top bar to Production before editing sync streams.
- The website import is live (Ledger → Import from bank), and the app understands transfers. TestFlight build 18 has the app side.
- Still to do in step A: importing on the phone.

**Theme fix, same day:** the app's theme setting did nothing until relaunch, because `RootView` applied a non-observable copy of the setting outside `SignedInRoot`'s observable one, and an outer `.preferredColorScheme` wins. Now one `AppearanceState` (`Baseline/Settings/AppearanceState.swift`), owned by `RootView` and shared with `AppEnvironment`, is applied once at the root. TestFlight **build 19**.

---

## Update — 2026-12-14: own banks, visual column matching, bulk accounts and categories (website)

- Owner request: define their own banks, saved to the household; more visual column matching; manage saved layouts; bulk import of accounts and categories. **Website first; the phone follows only once the owner is happy with how the website works.**
- Migration `20261214000000_bank_layouts_and_bulk_setup.sql` is applied to production:
  - `import_profiles` are now named banks: unique by `lower(trim(name))`, no longer by header signature.
  - New RPC `import_accounts_and_categories`: all or nothing, skips names that already exist, capped at 500 rows and 1 MB.
- Website:
  - The import page asks "Which bank is this file from?" It picks the bank only when exactly one saved bank fits the file.
  - New banks are set up with `ColumnMapper`: a role drop-down per column and a live preview. Banks are saved before anything is imported.
  - New pages: **Settings → Banks** (rename, edit columns with a sample file, delete) and **Settings → Import accounts & categories** (CSV templates, preview, add).
  - The RCU preset also reads files with the account number left in column A.
- **The lock** on the setup import is still to come with envelope balances (step C).
- Not fixed (LOW): a bank whose mapping no longer decodes is hidden from the Banks page. Description columns are saved in column order.
- **Same day:** the website's first-run setup (`SetupWizard`) can import accounts and categories from the same CSV templates (`SetupFileImport`). Imported rows join the setup lists, where they can still be edited before saving. When categories are imported, the suggested starter categories are unticked. No migration was needed. The phone's first-run setup does not have this yet.

---

## Update — 2026-12-24: envelopes on the website (step B started)

- Commits `da80656`, `f7c0c3c` and `c8365ad` (made 2026-12-14) were pushed on 2026-12-24, after the owner applied migration `20261215000000_envelopes.sql` to production.
- The new table is `envelope_entries`. A `start` entry records what is in an envelope on a given day. `adjust` entries add or take out money. A move between envelopes is two `adjust` entries that share a `move_id`. Balance = the latest start + later adjusts − reconciled spending after its `as_of` day + reconciled refunds.
- Website: a new Envelopes page (set, add, take out, move), plus reconciling in the ledger.
- **Not done yet:** `envelope_entries` is not in the PowerSync sync streams, and the phone has no envelope code (website first, by owner decision). Envelopes don't replace the monthly-limit budgets yet, and there are no paycheque top-ups yet.

---

## Update — 2026-12-24: categories with envelope starting amounts

- Owner request: one import that adds categories and sets their envelopes' starting amounts.
- **Settings → Import accounts & categories → Categories and envelope amounts**. The template has Name, Type and Starting amount, and the page has a "Starting amounts count from" day (today by default, never in the future).
- Owner decisions:
  - A name already in Baseline is not added again, but its envelope **is set** to the file's amount, like pressing Set on the Envelopes page. An empty amount leaves the envelope alone.
  - **No once-only lock for now.** The lock from the step C plan is deferred.
- Migration `20261224000000_import_categories_with_envelopes.sql` is applied to production. It adds the RPC `import_categories_with_envelopes(target_household, new_rows, starting_day)`, which is all or nothing. Income, system, archived and duplicate-named categories can't take an amount. It has 13 pgTAP tests.
- The first-run setup's categories import still ignores the amount column.
- From the review, not fixed (LOW): the server accepts a future starting day (the website refuses one), and the preview doesn't show the envelope balance an import will replace.

**Same day: envelope amounts in first-run setup.** The website's setup wizard has a new **Envelopes** step between Categories and Done, with one amount box per chosen spending category. The categories file import in the wizard now uses the template with the Starting amount column and fills those boxes. Amounts count from today. Migration `20261225000000_setup_envelope_amounts.sql` (applied to production) replaces `complete_household_setup` with a version that takes an optional `starting_day` and a per-category `starting_minor_units`, saved in the same transaction. It refuses a starting day more than one day in the future. Older clients that send three arguments still work. The phone's first-run setup does not have envelope amounts yet.

**Same day: left to put in envelopes.** Owner request: a zero-based figure. Home (under Net worth) and the Envelopes page show **Left to put in envelopes** = net worth in the household currency minus the envelopes' balances. Owner decisions: net worth stays, with this figure shown beside it; **an overspent envelope counts as $0 set aside**, so overspending has to be covered from this figure. The calculation is `leftToAssign` in `web/src/domain/envelopes.ts`. Both pages take the currency from `ledgerCurrency`, the first account not archived. Unreconciled spending lowers the figure until it is reconciled. The phone doesn't show it yet.

**Same day: the phone app stuck on "Getting your household ready…".** Cause: the free-plan PowerSync instance stopped itself on 2026-12-18 after a week with no app connections. The owner had only used the website, which doesn't use PowerSync. Its hostname stopped resolving (NXDOMAIN). The owner redeployed it from the dashboard on 2026-12-24. **Same instance and URL; no app change needed.** `SignedInRoot.checkFirstRun` waits for `waitForFirstSync()` with no timeout, so an unreachable instance means an endless spinner. **Open:** the owner hasn't yet decided between PowerSync Pro and keeping the free plan, or on making the app open its local copy, or show a retry message, when sync can't be reached.

---

## Update — 2026-12-24: envelopes on the phone (TestFlight build 21)

- Owner request: the iOS app should match the website. Owner decisions: **Envelopes replaces the Budgets tab** (the `AppTab.budgets` case keeps its raw value; only its title changed). The phone gets all four parts: the Envelopes tab, reconciling, the Home figure, and the setup step.
- **Sync and domain:**
  - `envelope_entries` is in `LedgerSchema`, `LedgerQueries` and `LedgerStore`.
  - `TransactionSnapshot.isReconciled` is new.
  - `EnvelopeCalculator` mirrors `web/src/domain/envelopes.ts`, including `leftToAssign` and `householdCurrency`.
  - `EnvelopeService` does set, adjust, move and undo; `TransactionService.setReconciled` marks lines.
- **UI:**
  - `Baseline/Features/Envelopes/` holds the list, detail with history and undo, the action sheet, and "Enter amounts".
  - The Ledger has a Reconcile mode (tick and mark), swipe right to reconcile or unreconcile, a "Not reconciled" label, and a Reconciled filter.
  - Home shows `LeftToAssignCard`.
  - First-run setup has an Envelopes step; `HouseholdSetupService` writes the starts in the same transaction.
- **Differences from the website:** the keypad has no minus, so an overspent amount is set in the envelope's "Set amount" sheet with a toggle. `BudgetListView` is now reachable only through budget deep links.
- CI is green: 528 tests, 0 failures, no code warnings. TestFlight **build 21** has all of this. Build 20 was cancelled while waiting for a Mac.
- **Owner action:** `powersync/sync-config.yaml` now includes `envelope_entries`. The owner must deploy it in the PowerSync dashboard (Production) or the phone's Envelopes tab stays empty. Not yet confirmed.
- Not fixed (MEDIUM, by decision): Left to put in envelopes uses net worth without entries that have no account, the same as the website.

**Same day:** the owner deployed the `envelope_entries` sync stream in PowerSync Production (Sync Streams version 5). Envelope amounts now show on the phone (build 21), matching the website.

---

## Update — 2026-12-31: refunds into spending categories (build 22)

- Owner report: when importing a credit, the only category choices were No category and Transfer. The household has no income categories, and money in could only take income or "both" categories.
- Owner decision: **money in may also take a spending (expense) category**, where it counts as a refund back into that envelope. Money out still can't take an income category, and transfers still take none. The rule is the same in `categoryAllows` (`web/src/domain/types.ts`) and `CategoryKind.allows` (iOS); the server has no kind check.
- Known effect: Insights shows a refund under money in, in its category. It doesn't reduce that category's spending.
- The website is live; TestFlight **build 22** has the phone side. CI green.
