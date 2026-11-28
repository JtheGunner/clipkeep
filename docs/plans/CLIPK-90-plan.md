# CLIPK-90: Rename Clipkeep to ClipKnot Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rename the project, app and repository to ClipKnot, and let an existing Clipkeep installation start ClipKnot with its history, snippets and parked secrets.

**Architecture:** The rename comes first as one mechanical, build-green change, so the new names exist in `AppInfo`. The old names then live only as literals in a new `LegacyNames` enum that the migration code reads. A `LegacyMigration` runs before the database opens: it copies the data directory, then the database key, then the vault item, and never deletes or modifies anything under the old names.

**Tech Stack:** Swift 6, SwiftPM, swift-testing, SQLCipher.swift, macOS Keychain (Security framework), bash release scripts, GitHub Actions.

**Spec:** `docs/plans/CLIPK-90-design.md`

## Global Constraints

- New names: display `ClipKnot`, bundle id `li.wuermli.clipknot`, import bundle id `li.wuermli.clipknot.import`, packages `ClipKnot` / `ClipKnotCore` / `ClipKnotEval` / `ClipKnotCoreTests`, eval product `clipknot-eval`, support directory `ClipKnot`, database file `clipknot.db`, release asset `ClipKnot-<version>.zip`, cask `clipknot`, repository `JtheGunner/clipknot`.
- The signing identity name `Clipkeep Local Signing` stays unchanged everywhere.
- Left untouched: `docs/plans/CLIPK-54-*`, `docs/plans/CLIPK-65-*`, existing `CHANGELOG.md` entries.
- The migration never deletes, moves or overwrites anything under the old names, and never overwrites existing new data.
- No hardcoded user data; all identifiers English; user-facing text keeps its current language (German in the app).
- Run `./scripts/test.sh --filter <Suite>` while iterating; `./scripts/test.sh` and `./scripts/lint.sh` before each commit that ends a task.
- Commit messages: `<type>: <description>`, English, no attribution trailers. The branch is `chore/CLIPK-90-rename-project-and-repo-name-collision`; never commit to `main`.

## Review Focus

- Old data directory exists, new one also exists: the new database is left untouched (`DataDirectoryMigrationTests`).
- The copy fails halfway (unwritable target): no partial `clipknot.db*` remains and the error is thrown, not swallowed (`DataDirectoryMigrationTests`).
- Old key exists but no old database, or old database but no old key: the migration neither invents a key nor copies an unreadable database (`LegacyMigrationTests`).
- The old app is still running while ClipKnot starts: the migration refuses and names the reason, before touching anything (`LegacyMigrationTests`).
- A second launch after a completed migration changes nothing and does not prompt the Keychain again (`LegacyMigrationTests`).

---

### Task 1: Mechanical rename

**Files:**
- Modify: `Package.swift`, everything under `Sources/` and `Tests/`, `Resources/Clipkeep.entitlements` (rename to `ClipKnot.entitlements`), `scripts/bundle-app.sh`, `scripts/release.sh`, `scripts/eval.sh`
- Rename (`git mv`): `Sources/Clipkeep` → `Sources/ClipKnot`, `Sources/ClipkeepCore` → `Sources/ClipKnotCore`, `Sources/ClipkeepEval` → `Sources/ClipKnotEval`, `Tests/ClipkeepCoreTests` → `Tests/ClipKnotCoreTests`, `assets/logo/clipkeep*` → `assets/logo/clipknot*`, `assets/logo/png/clipkeep-*` → `assets/logo/png/clipknot-*`
- Test: `Tests/ClipKnotCoreTests/AppInfoTests.swift`

**Interfaces:**
- Produces: `AppInfo.name == "ClipKnot"`, `AppInfo.bundleIdentifier == "li.wuermli.clipknot"`; modules `ClipKnotCore`, targets as in Global Constraints. Later tasks import `ClipKnotCore`.

- [ ] **Step 1: Write the failing test.** In `AppInfoTests.swift` assert `AppInfo.name == "ClipKnot"` and `AppInfo.bundleIdentifier == "li.wuermli.clipknot"`, and that `TextImporter.importBundleID == "li.wuermli.clipknot.import"`. Run it against the old module name `ClipkeepCore`: `./scripts/test.sh --filter AppInfoTests`. Expected: FAIL on the three values.
- [ ] **Step 2: Move the files** with `git mv` as listed above, so history follows the files. Expected: `git status` shows renames, not delete-and-add.
- [ ] **Step 3: Replace the name in tracked text files** in `Package.swift`, `Sources/`, `Tests/`, `scripts/`, `Resources/`. Map `Clipkeep`→`ClipKnot`, `clipkeep`→`clipknot`, `CLIPKEEP`→`CLIPKNOT` in that order of specificity, and skip the line `Clipkeep Local Signing` wherever it occurs (`bundle-app.sh` default identity and comments, `create-signing-identity.sh`). Do not touch `.github/` or `docs/` in this task.
- [ ] **Step 4: Build and read the diff of string literals.** Run `swift build` and `git diff -U0 | grep '^+' | grep -i 'knot'`. Check that German UI strings such as the menu description (`"\(AppInfo.name) pausiert"`), the Automation usage description in `bundle-app.sh`, and `NSToolbar(identifier:)` read correctly.
- [ ] **Step 5: Run everything.** `./scripts/test.sh` all pass, `./scripts/lint.sh` clean, `./scripts/bundle-app.sh` produces `build/ClipKnot.app` with executable `ClipKnot`, `CFBundleIdentifier` `li.wuermli.clipknot`.
- [ ] **Step 6: Commit** `refactor: rename Clipkeep to ClipKnot in code, assets and scripts`.

Note for the implementer: after this task the app reads and writes `ClipKnot/clipknot.db` and Keychain items under `li.wuermli.clipknot`. An existing Clipkeep installation therefore looks empty until Tasks 2 to 5 are done; do not run the new build against real data before then.

### Task 2: Legacy names and data directory migration

**Files:**
- Create: `Sources/ClipKnotCore/Migration/LegacyNames.swift`, `Sources/ClipKnotCore/Migration/DataDirectoryMigration.swift`
- Modify: `Sources/ClipKnot/AppDatabase.swift`, `Sources/ClipKnotEval/main.swift` (use the shared path constants)
- Test: `Tests/ClipKnotCoreTests/DataDirectoryMigrationTests.swift`

**Interfaces:**
- Produces:
  - `enum LegacyNames { static let supportDirectory = "Clipkeep"; static let databaseFile = "clipkeep.db"; static let bundleIdentifier = "li.wuermli.clipkeep" }`
  - `AppInfo.supportDirectoryName = "ClipKnot"`, `AppInfo.databaseFileName = "clipknot.db"` (add to `AppInfo`; `AppDatabase` and the eval tool use them instead of literals)
  - `struct DataDirectoryMigration { init(supportRoot: URL); func run() throws -> Outcome }` with `enum Outcome { case notNeeded, copied, alreadyMigrated }`
  - `enum DataDirectoryMigrationError: Error, Equatable { case copyFailed(String) }`

- [ ] **Step 1: Write failing tests** in `DataDirectoryMigrationTests` using a temporary `supportRoot`: (a) only old directory with `clipkeep.db`, `clipkeep.db-wal`, `clipkeep.db-shm` → `run()` returns `.copied`, the three new files exist with identical bytes, the old files still exist, the new directory has mode `0o700`; (b) no old directory → `.notNeeded`, nothing created; (c) old and new both exist, new `clipknot.db` has different bytes → `.alreadyMigrated`, new bytes unchanged; (d) old directory has only `clipkeep.db` (no WAL files) → `.copied` without error; (e) the target directory is made unwritable so the copy of the second file fails → throws `.copyFailed`, and no `clipknot.db*` file remains; (f) calling `run()` twice → second result `.alreadyMigrated`.
- [ ] **Step 2: Run** `./scripts/test.sh --filter DataDirectoryMigrationTests`. Expected: FAIL, type not defined.
- [ ] **Step 3: Implement** `DataDirectoryMigration`. Done state is "new database file exists". Copy to a temporary sibling directory name first, then rename into place, so a failure leaves no partial `ClipKnot` directory; set `0o700` on the final directory. Copy only the three known file names, skipping those that do not exist.
- [ ] **Step 4: Wire the constants.** `AppDatabase.open` and `ClipKnotEval/main.swift` read the path from `AppInfo.supportDirectoryName` / `AppInfo.databaseFileName`; the eval error message uses `AppInfo.name`.
- [ ] **Step 5: Run** `./scripts/test.sh --filter DataDirectoryMigrationTests` → PASS; `./scripts/lint.sh` clean.
- [ ] **Step 6: Commit** `feat: copy the Clipkeep data directory to ClipKnot on first launch`.

### Task 3: Database key migration

**Files:**
- Modify: `Sources/ClipKnotCore/Storage/DatabaseKeyStore.swift`
- Create: `Sources/ClipKnotCore/Migration/DatabaseKeyMigration.swift`
- Test: `Tests/ClipKnotCoreTests/DatabaseKeyMigrationTests.swift`

**Interfaces:**
- Consumes: `KeychainDatabaseKeyStore.loadExistingKey()`, `LegacyNames.bundleIdentifier`
- Produces:
  - `KeychainDatabaseKeyStore.store(_ key: Data) throws` — adds the item with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`; throws `KeyStoreError.corruptKey` when `key.count != 32`
  - `struct DatabaseKeyMigration { init(legacy: KeychainDatabaseKeyStore, current: KeychainDatabaseKeyStore); func run() throws -> Outcome }`, `enum Outcome { case notNeeded, copied, alreadyPresent }`

- [ ] **Step 1: Write failing tests** in the style of `KeychainDatabaseKeyStoreTests` (unique test service names, `defer` cleanup): (a) key only in legacy → `.copied` and `current.loadExistingKey() == legacyKey`, legacy key still present; (b) no legacy key → `.notNeeded`, `current.loadExistingKey()` still throws `.missingKey` (no key is invented); (c) key in both with different values → `.alreadyPresent`, current value unchanged; (d) `store` with a 31-byte key throws `.corruptKey`; (e) second `run()` after (a) → `.alreadyPresent`.
- [ ] **Step 2: Run** `./scripts/test.sh --filter DatabaseKeyMigrationTests`. Expected: FAIL.
- [ ] **Step 3: Implement** `store(_:)` next to `create()` (share the attribute dictionary with it) and `DatabaseKeyMigration.run()`: current present → `.alreadyPresent`; else legacy present → `store` → `.copied`; else `.notNeeded`. Only read the legacy item when the current one is missing, so a finished migration never touches the old item again.
- [ ] **Step 4: Run** the filter → PASS; full suite and lint.
- [ ] **Step 5: Commit** `feat: copy the database key to the ClipKnot Keychain service`.

### Task 4: Vault migration

**Files:**
- Modify: `Sources/ClipKnotCore/Secrets/SecretVault.swift`
- Test: `Tests/ClipKnotCoreTests/SecretVaultMigrationTests.swift` (plus the existing vault tests must stay green)

**Interfaces:**
- Consumes: `KeychainSecretVault.defaultService`, `LegacyNames.bundleIdentifier`
- Produces: `KeychainSecretVault.init(service: String = defaultService, previousService: String? = nil)`. When the consolidated item is absent under `service + ".v2"` and `previousService + ".v2"` holds one, its contents are copied into the new item on first load. The previous item is left in place. The existing per-secret legacy migration keeps working for `service`.

- [ ] **Step 1: Write failing tests** with unique service names: (a) secrets stored via a vault on service `A`, then a vault with `service: B, previousService: A` returns the same keys and values and `A` still holds them; (b) `B` already holds different secrets → they win, nothing from `A` is merged; (c) `previousService` is nil → behaviour unchanged; (d) after (a), a second `B` vault instance does not need `A` (delete `A`'s item, read again, values still there).
- [ ] **Step 2: Run** `./scripts/test.sh --filter SecretVaultMigrationTests`. Expected: FAIL.
- [ ] **Step 3: Implement** in `loaded()`: after `loadConsolidated()` returns empty and the item does not exist, read the previous consolidated item with the same decoding; if found, `save` it under the new service. A previous item that cannot be read (denied access) is treated as absent and retried next launch.
- [ ] **Step 4: Run** filter, then the full suite and lint → PASS.
- [ ] **Step 5: Commit** `feat: carry parked secrets over from the Clipkeep Keychain item`.

### Task 5: Orchestration and launch

**Files:**
- Create: `Sources/ClipKnotCore/Migration/LegacyMigration.swift`
- Modify: `Sources/ClipKnot/AppDatabase.swift`, `Sources/ClipKnot/AppDelegate.swift`
- Test: `Tests/ClipKnotCoreTests/LegacyMigrationTests.swift`

**Interfaces:**
- Consumes: the three migrations from Tasks 2 to 4.
- Produces:
  - `struct LegacyMigration { init(supportRoot: URL, legacyKeyStore: KeychainDatabaseKeyStore, currentKeyStore: KeychainDatabaseKeyStore, isLegacyAppRunning: @Sendable () -> Bool); func run() throws }`
  - `enum LegacyMigrationError: Error, Equatable, LocalizedError { case legacyAppRunning }` with a German `errorDescription` that tells the user to quit Clipkeep first (user-facing text).
  - `AppDatabase.open` runs `LegacyMigration` before opening; `AppDelegate` builds the vault as `KeychainSecretVault(previousService: LegacyNames.bundleIdentifier + ".parked-secrets")`.

- [ ] **Step 1: Write failing tests**: (a) old directory plus old key, legacy app not running → `run()` copies both, a `Database` opened on the new path with the new key reads a row written beforehand into the old database; (b) `isLegacyAppRunning` returns true and old data exists → throws `.legacyAppRunning`, no new file and no new key created; (c) legacy app running but nothing to migrate → no throw; (d) old database exists but no old key → the data step is skipped and the error is surfaced as `KeyStoreError.missingKey` without a copied database; (e) a second `run()` is a no-op and does not read the legacy Keychain item (use a legacy store service that is deleted after the first run and assert no throw).
- [ ] **Step 2: Run** `./scripts/test.sh --filter LegacyMigrationTests`. Expected: FAIL.
- [ ] **Step 3: Implement** `LegacyMigration.run()`: nothing to migrate (no old directory and no old key) → return; legacy app running → throw before any write; then key first, directory second, so a failed key step never leaves a copied database without its key. `isLegacyAppRunning` in production is `!NSRunningApplication.runningApplications(withBundleIdentifier: LegacyNames.bundleIdentifier).isEmpty`.
- [ ] **Step 4: Surface errors.** `AppDatabase.open` throws the migration error; the existing "app keeps running and shows the problem in its menu" path in `AppDelegate` displays `errorDescription`. Add a test or an assertion in the existing menu-availability test style if the menu text is testable; otherwise note it for the manual checklist.
- [ ] **Step 5: Run** full suite and lint → PASS.
- [ ] **Step 6: Commit** `feat: run the Clipkeep migration before the database opens`.

### Task 5b: Bitwarden marker compatibility

**Files:**
- Modify: `Sources/ClipKnotCore/Bitwarden/BitwardenClient.swift`, `Sources/ClipKnotCore/Migration/LegacyNames.swift`
- Test: `Tests/ClipKnotCoreTests/BitwardenCLITests.swift` (or the suite that covers marker parsing)

**Interfaces:**
- Consumes: `BitwardenCLIClient.markerFieldName` (`"clipknot-id"` after Task 1), `BitwardenNote.clipknotID`
- Produces: `LegacyNames.bitwardenMarkerField = "clipkeep-id"`. New vault notes are written with `clipknot-id`. When listing notes, a note counts as marked when it carries `clipknot-id` or, if that is absent, the legacy `clipkeep-id`; its value fills `BitwardenNote.clipknotID`.

- [ ] **Step 1: Write failing tests** with a note that has only the `clipkeep-id` field, one with only `clipknot-id`, and one with both (the new field wins): all three produce the right `clipknotID`; a note with neither produces nil.
- [ ] **Step 2: Run** the new tests. Expected: FAIL for the legacy-only case.
- [ ] **Step 3: Implement** the dual read at the field lookup (`BitwardenClient.swift`, the `fields?.first { ... }` expression). Writing is unchanged.
- [ ] **Step 4: Run** the full suite and lint → PASS.
- [ ] **Step 5: Commit** `fix: keep recognising Bitwarden notes marked by Clipkeep`.

### Task 6: Release scripts and CI

**Files:**
- Modify: `.github/workflows/release.yml`, `docs/releasing.md`, `scripts/release.sh` (if Task 1 left comments), `.github/` other workflows if they mention the name

**Interfaces:**
- Consumes: asset name `ClipKnot-<version>.zip`, app path `build/ClipKnot.app`, cask `clipknot`.

- [ ] **Step 1: Replace the name** in `release.yml` (`build/ClipKnot.app`, checksum file `build/ClipKnot-$VERSION.zip.sha256`, `Casks/clipknot.rb`, branch `release/clipknot-$VERSION`, commit and PR titles, body). Keep `SIGNING_IDENTITY: Clipkeep Local Signing`; add a one-line comment saying it is a certificate name, not the product name.
- [ ] **Step 2: Update `docs/releasing.md`** the same way, with the same exception.
- [ ] **Step 3: Verify** `grep -rniE 'clipkeep' .github docs/releasing.md scripts | grep -v 'Local Signing'` prints nothing; `bash -n` on every changed script; `./scripts/release.sh` with `VERSION=0.0.0-test` produces `build/ClipKnot-0.0.0-test.zip` and its `.sha256`.
- [ ] **Step 4: Commit** `ci: publish ClipKnot release assets and cask updates`.

### Task 7: Documentation and final gate

**Files:**
- Modify: `README.md`, `CONTRIBUTING.md`, `eval/README.md` (it still names `clipkeep-eval`), `docs/manual-e2e-checklist.md`, `docs/pasteboard-spike.md` if it names the product, `CHANGELOG.md`

- [ ] **Step 1: README and CONTRIBUTING.** New name, commands (`ClipKnot.app`, `brew install --cask JtheGunner/tap/clipknot`, `ClipKnot-<version>.zip`), repository URL `JtheGunner/clipknot`. Correct the sentence that says the Accessibility and Automation grants survive every update: they are bound to the bundle identifier and have to be granted again once after the rename; the Keychain prompt may appear once.
- [ ] **Step 2: Manual checklist.** Add a section "Upgrade from Clipkeep": install 0.2.0 with data and a parked secret, quit it, start ClipKnot, confirm history, snippets and the parked secret, note the prompts that appeared, confirm that starting ClipKnot with Clipkeep still running shows the quit-first message.
- [ ] **Step 3: CHANGELOG.** Under *Unreleased*: renamed to ClipKnot, first launch copies data from Clipkeep (old data is kept), one-time prompts, cask renamed. Leave older entries as they are.
- [ ] **Step 4: Gates.** `grep -rniI clipkeep . --exclude-dir=.git --exclude-dir=.build --exclude-dir=.worktrees` finds only: `docs/plans/CLIPK-54-*`, `docs/plans/CLIPK-65-*`, `docs/plans/CLIPK-90-*`, earlier `CHANGELOG.md` entries, the `LegacyNames` file and its tests, and `Clipkeep Local Signing`. Then `./scripts/test.sh`, `./scripts/lint.sh`, and `go run ./cmd/doc-drift-checker check --base main` (or `/Users/jeffry/go/bin/doc-drift-checker check --base origin/main --format github`) pass.
- [ ] **Step 5: Commit** `docs: describe the ClipKnot rename and the upgrade path`.

## After the merge (by hand, not part of the branch)

1. Search Swissreg, EUIPO and WIPO for "ClipKnot" and "Slipknot" in classes 9 and 42; stop if a conflict appears.
2. Rename the GitHub repository to `clipknot` and run `git remote set-url origin https://github.com/JtheGunner/clipknot.git` in every local clone.
3. In `JtheGunner/homebrew-tap` add `Casks/clipknot.rb` and mark `Casks/clipkeep.rb` deprecated with `clipknot` as replacement; check that the release workflow's `HOMEBREW_TAP_GITHUB_TOKEN` still reaches the tap.
4. Cut the first release under the new name and run the "Upgrade from Clipkeep" checklist on this Mac.
