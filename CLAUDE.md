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

## Current build status (as of last session)

Built via an `orchestrator` agent delegating to `planner`, `architect`, `tdd-guide`, `code-reviewer`, `security-reviewer`, `doc-updater`. Work was repeatedly interrupted by Claude session/rate limits (a recurring theme — expect this again; see "Resuming" below), and was manually **stopped by the user mid-task** to switch machines/windows, not because it was finished.

**Committed (18 commits on `main`):** Money/domain value types, date-range handling, dark-first design system tokens + components, domain snapshots, `RecurrenceScheduler`, all calculators (budget progress, account balance, category breakdown, cashflow, transaction filter/grouper), SwiftData schema + records + repositories + services + seeding, draft validators, `DeepLinkParser`, biometric authenticator abstraction + settings store, app-lock state machine/gate/lock screen/privacy cover, app shell + typed navigation, Transactions feature (list/detail/editor/filter), Accounts + Categories features (list/editor/delete flows), Budgets feature (list/detail/editor), Insights feature (charts/breakdown), and Budgets/Insights/Recurring view models. A CI workflow (`.github/workflows/ci.yml`) exists and runs on macOS runners; a TestFlight workflow (`.github/workflows/testflight.yml`) exists but is currently **inert/scaffolded only** — no Fastlane lanes or secrets wired yet.

**Uncommitted on disk (not yet committed — review before continuing):**
- `Baseline/Features/Home/HomeViewModel.swift` (view model only — `HomeView.swift` UI does not exist yet)
- `Baseline/Features/Recurring/RecurringEditorView.swift`
- `Baseline/Features/Recurring/RecurringListView.swift`

**Known gaps / not yet started:**
- `HomeView.swift` (dashboard screen tying features together) — only its view model exists
- Settings feature **UI** — `Baseline/Settings/` has the data layer (`SettingsStore`, `UserDefaultsSettingsStore`, `InMemorySettingsStore`, `SettingsKeys`) but no `SettingsView`/`PrivacySettingsView` screens
- `code-reviewer` and `security-reviewer` passes had not run yet (were queued next when work was stopped)
- `doc-updater` pass (README, this file's eventual proper update) had not run — this CLAUDE.md was written manually by the assistant, not by doc-updater
- No README.md exists yet
- Fastlane (`Fastfile`/`Matchfile`) + the 6 GitHub Actions secrets (`TEAMID`, `FASTLANE_ISSUER_ID`, `FASTLANE_KEY_ID`, `FASTLANE_KEY`, `GH_PAT`, `MATCH_PASSWORD`) for the real TestFlight pipeline have **not** been set up yet — this was explicitly deferred until the app build itself settled down. This is the next major piece of work the user wants (modeled on the LoopWorkspace fastlane+GitHub Actions+TestFlight pattern).
- There is also a "3 decisions + 1 hard finding" the planner/orchestrator flagged as needing the user's input at some point during the build, but the actual content was **never successfully delivered** across multiple rate-limit interruptions — this is still an open thread to chase down if it matters, or it may be moot if the relevant code has since been written with reasonable defaults (check recent commits/PRs for anything marked as a judgment call).

## Resuming in a new window

1. `cd /home/bklassen/projects/quanto_dupe && git log --oneline && git status --short` to see current state (it may have moved on since this was written).
2. Review the uncommitted files listed above for completeness before committing.
3. Continue via the `orchestrator` agent (previous instance was named/id `a519da0058cb59aed` in the prior session, but agent IDs don't carry over sessions — you'll spawn a fresh one) with a brief covering: finish Home view + Settings UI, run code-reviewer + security-reviewer, run doc-updater for a real README, then set up the Fastlane/GitHub Actions TestFlight pipeline.
4. Expect to hit Claude session rate limits repeatedly on long agent runs — this happened many times during the initial build (limits reset at various times, tracked in conversation history, not persisted anywhere else). Commit incrementally and keep sub-agent task scopes small to minimize lost work per interruption.
5. Remember: no local Xcode/build/test on this machine. All real verification happens through the GitHub Actions macOS runners once pushed.

## Git conventions

- Conventional commit format (`feat:`, `fix:`, `chore:`, `ci:`, etc.)
- **No AI attribution/co-author lines in commit messages** — user's global git-workflow config has this disabled for this project.
- Don't push to GitHub remotes without being asked — none has been configured yet.
