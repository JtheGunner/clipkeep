# CLIPK-90: Rename Clipkeep to ClipKnot

## Why

The name "Clipkeep" is already used by many clipboard managers. The project, repository and app move to **ClipKnot**. Existing installations must keep their history, snippets and parked secrets.

The name was checked on 2026-11-28 against GitHub, npm, PyPI, crates.io, Homebrew and the App Store. `clipknot.com` is registered; `.app`, `.io`, `.dev`, `.net`, `.org` and `.ch` are free. One unrelated empty GitHub repository carries the name. Trademark registers (Swissreg, EUIPO, WIPO) were **not** searched. The name is a deliberate play on the band Slipknot, which is a known brand, so a trademark search in classes 9 and 42 is a gate before the first release under the new name.

## Goals

- Every user-visible and developer-visible occurrence of the old name is replaced, except where listed under non-goals.
- A machine running Clipkeep 0.2.x starts ClipKnot with its full history, snippets and parked secrets, with no manual step beyond a one-time system prompt.
- Build, lint and the full test suite pass; a release build is produced and checked.

## Non-goals

- Renaming the YouTrack project key `CLIPK`.
- Renaming the signing identity `Clipkeep Local Signing`. A different certificate would invalidate the existing Keychain, Accessibility and Automation grants. The name is internal to CI and the signing keychain.
- Rewriting `docs/plans/` and earlier `CHANGELOG.md` entries. They are history and keep the old name.
- Deleting any data under the old name.

## Approaches considered

| Approach | Trade-off | Decision |
|---|---|---|
| A. One branch: migration first, then mechanical rename, then docs and CI | One review, one release, tests cover the whole path; large but mostly mechanical diff | **Chosen** |
| B. Two releases: dual-location reader under the old name, rename later | Rollback path, but two releases and two cask updates for a single user | Rejected |
| C. Rename only what users see, keep internal identifiers | Smallest change, no migration, old name stays in code forever | Rejected |

## Design

### Identifiers

| Item | Old | New |
|---|---|---|
| Display name (`AppInfo.name`) | `Clipkeep` | `ClipKnot` |
| Bundle identifier | `li.wuermli.clipkeep` | `li.wuermli.clipknot` |
| Import bundle id | `li.wuermli.clipkeep.import` | `li.wuermli.clipknot.import` |
| SwiftPM package, library, app | `Clipkeep`, `ClipkeepCore` | `ClipKnot`, `ClipKnotCore` |
| Eval tool target / product | `ClipkeepEval` / `clipkeep-eval` | `ClipKnotEval` / `clipknot-eval` |
| Test target | `ClipkeepCoreTests` | `ClipKnotCoreTests` |
| App bundle and executable | `Clipkeep.app` | `ClipKnot.app` |
| Application Support directory, database | `Clipkeep/clipkeep.db` | `ClipKnot/clipknot.db` |
| Keychain database key service | `li.wuermli.clipkeep` | `li.wuermli.clipknot` |
| Keychain vault service | `li.wuermli.clipkeep.parked-secrets` (+ `.v2`) | `li.wuermli.clipknot.parked-secrets` (+ `.v2`) |
| Logo files | `assets/logo/clipkeep*` | `assets/logo/clipknot*` |
| Release asset, cask | `Clipkeep-<version>.zip`, `clipkeep` | `ClipKnot-<version>.zip`, `clipknot` |
| GitHub repository | `JtheGunner/clipkeep` | `JtheGunner/clipknot` |

The logo artwork itself is out of scope: only the file names change. A new mark is a separate issue.

### Migration (test-first)

`ClipKnotCore` gets a `LegacyMigration` that runs once at launch before the database is opened. It never deletes or modifies anything under the old name, so it can be repeated and the old app still works.

1. **Data directory.** If `Application Support/ClipKnot/` does not exist and `Application Support/Clipkeep/` does, create the new directory with mode `0700` and copy `clipkeep.db` and its `-wal` / `-shm` companions to `clipknot.db`, `clipknot.db-wal`, `clipknot.db-shm`. A failed copy removes the partial new files and surfaces the error; the app does not start with an empty database in that case.
2. **Database key.** If no key exists under the new service and one exists under the old service, read it and store it under the new service with the same accessibility attribute. A key is never regenerated while an old database was copied, because that would make the copy unreadable.
3. **Vault.** The existing legacy migration in `KeychainSecretVault` already moves per-secret items into one consolidated item. Extend it so the consolidated item under the old service name is copied into the new service name.
4. **Idempotence.** The presence of the new database and the new key marks the migration as done. Running it twice changes nothing.

Open implementation detail for the builder: the old Keychain items are protected by an access list bound to the old code signature. The default designated requirement of the self-signed build contains the bundle identifier, so the first read of the old items by `ClipKnot.app` probably triggers one Keychain password prompt. Verify this on a real build; if confirmed, the migration shows a short explanation before the prompt and the release notes mention it. The Accessibility and Automation grants are bound to the bundle identifier and have to be granted again.

### Order of work inside the branch

1. Mechanical rename with `git mv` for the targets, directories, tests and logo files, then identifiers, string literals, `Package.swift`, entitlements file name and `Info.plist` keys in `scripts/bundle-app.sh`. The build and the full suite must pass after this step. It comes first so the new names exist in `AppInfo`; the old names then appear only as literals in a `LegacyNames` enum.
2. `LegacyMigration` with tests, in four parts: data directory, database key, vault item, launch wiring. Key and vault tests use unique service names in the real Keychain, like the existing `KeychainDatabaseKeyStoreTests`.
3. Scripts and CI: `bundle-app.sh`, `release.sh`, `eval.sh`, `release.yml` (asset name, cask name, branch and PR titles), `docs/releasing.md`.
4. Docs: `README.md` (install commands, repository URL, Gatekeeper and grant notes), `CONTRIBUTING.md`, `docs/manual-e2e-checklist.md`, and a `CHANGELOG.md` entry under *Unreleased* that states the rename, the migration and the one-time prompts.
5. The doc-drift check must pass.

### Outside the branch (after merge, by hand)

- Run the trademark check; stop here if it finds a conflict.
- Rename the GitHub repository. GitHub redirects the old URL.
- Update the local remote URL.
- In `JtheGunner/homebrew-tap`, add `Casks/clipknot.rb` and mark `clipkeep` as deprecated with the replacement.
- Cut the first release under the new name and check the update path on this machine: install 0.2.0, create data, install the new release, confirm history, snippets and secrets.

## Acceptance criteria

Taken from CLIPK-90, with the migration made concrete:

- `grep -ri clipkeep` outside `docs/plans/`, earlier changelog entries, the signing identity name and the migration's own legacy constants finds nothing.
- Migration tests cover: fresh install, old data only, old data and new data already present, copy failure, second run.
- `./scripts/test.sh`, `./scripts/lint.sh` and the doc-drift check pass.
- A release build of `ClipKnot.app` starts on a machine with Clipkeep 0.2.x data and shows the existing history.

## Risks

- Keychain access prompt and re-granted permissions after the bundle identifier change (see above).
- A trademark objection because of the Slipknot reference. The fallback is a second rename, which this work makes cheaper because the names are centralised in `AppInfo`.
- Copying a database while the old app is running can capture an inconsistent WAL. The migration therefore also checks that no process with the old bundle identifier is running and asks the user to quit it first.
