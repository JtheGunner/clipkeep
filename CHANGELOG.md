# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Images from the history can be pasted again. <kbd>Return</kbd> on an entry of the type "Bild" in the palette puts the stored PNG or TIFF on the clipboard and pastes it into the app you came from; the copy button in the history window copies the image instead of its label. "Vorherige Zwischenablage wiederherstellen" brings back the previous clipboard even when it held an image, and the paste is not captured again as a new entry. <kbd>⌥</kbd><kbd>Return</kbd> (filters) and <kbd>⌘</kbd><kbd>Return</kbd> (paste queue) show a notice on an image, because both work on text. If the stored image cannot be read, the palette says so and pastes nothing.

### Changed

- The two migration key errors ("Schlüssel passt nicht", "Schlüssel fehlt") no longer fill the menu with a 200-character line. The menu shows a short title ending in "Details …"; clicking it opens a dialog with the full explanation and the recovery steps.

### Fixed

- A declined Keychain prompt for the previous version's parked secrets is no longer repeated. ClipKnot asks once per start; after a refusal the vault stays unusable until the next start, so macOS does not prompt again for every detected secret. As before, nothing is cached as empty and the new Keychain item is not created. A detected secret that cannot be parked is not stored, and a notification now says so ("Secret nicht gesichert").
- A `{{clipboard}}` template field stays empty when the clipboard is marked concealed or transient (for example by a password manager), not only when the secret detector flags the text. The check shares one list of markers with the clipboard backup of palette pastes.

## [0.3.0] - 2026-11-29

### Added

- Sticky notes: «Neue Notiz» in the menu or <kbd>⌃</kbd><kbd>⌥</kbd><kbd>K</kbd> opens a floating note that stays above other windows and can be moved and resized. Notes support bold, italic, bullet lists, checklists (☐ / ☑ marker lines, a click on the box ticks it) and simple tab-aligned tables, in five colours. Content, position, size and colour survive a restart; they are stored as RTF in a new `notes` table of the encrypted database (schema migration 17). Notes are separate from the clipboard history and are never searched, exported or cleaned up by retention. A stored position that is off every screen is moved onto the first screen, a damaged colour falls back to yellow. The close button hides a note; «Alle Notizen anzeigen» shows hidden ones again. A table is a tab-separated block with tab stops, not a real table object, and a checklist is a text marker line.
- The palette suggests what to paste next. When it opens without a query, up to three entries stand at the top with the subtitle "Vorschlag: …" and the signals behind them: the entry that followed the one you pasted last in earlier pastes ("Folge", within half an hour of that paste), entries you pasted into the app that is about to receive the paste ("Ziel-App"), entries copied in the running session ("Sitzung") and entries copied in earlier sessions of the same topic ("Thema"). It is a count over your local history, with no model and no network. Pastes from the palette are now logged (entry id, time and target app only, never text; removed together with the entry). The menu item "Nächste Einfügung vorschlagen" (on by default) switches the suggestions and the logging off. `./scripts/eval.sh --suggestions` replays fictional pastes and compares the hit rate with a palette that lists the latest copies; with `--real` it does the same on your own history, read-only and with numbers only (see `eval/README.md`). Apple Intelligence stays a possible optional follow-up.
- Copied images are captured. A PNG or TIFF on the clipboard (a screenshot, an image copied from a browser or an editor) becomes a history entry of the type "Bild" with the source app, shown in the history window and the palette with a label such as "Bild PNG, 12 KB (3fa9c1d2)". The bytes are stored in the encrypted database. Copying the same image again counts as a duplicate of the earlier entry. "Maximale Bildgrösse" in the "Erfassung" menu (1, 5, 10, 50 MB; default 10 MB) skips larger images. A copy that also carries text, a URL or files is still stored as text. The secret detector does not look into images, so a screenshot with a password is stored unchanged. Previews, text recognition and pasting images are not part of this change. The database gets a new column (schema version 16).
- Pasteboards group history entries under a name. The menu item "Pasteboards" creates, renames and deletes them and lists their entries; in the history window the "Pasteboard" button adds the selected entry to a pasteboard or removes it again, also into a new one. Entries in a pasteboard are never removed by retention or by emptying deleted items; deleting a pasteboard only ungroups its entries. Every entry in a pasteboard can have a shortcut (one word of letters, digits, - or _, not case sensitive) that is unique across all pasteboards: setting one that another entry already uses is refused and names the pasteboard that holds it. Typing a shortcut in the palette puts that entry on top, and `@Name` at the start of the palette query (for example `@Work docker`) searches that pasteboard only. The history window has a pasteboard filter in its toolbar. Pinned entries now always stand at the top of the palette and say "angeheftet". The database gets two tables (schema version 15); nothing existing changes.
- Global templates with fields. "Templates verwalten …" in the menu opens a window to create, edit and delete templates (a name and a text). Fields are written in double braces: `{{name}}` is free text, `{{name:date}}` a date (also `{{date}}`), `{{name:clipboard}}` the clipboard text (also `{{clipboard}}`) and `{{name:choice:a|b|c}}` one of the options; a name used twice is asked once. Templates are found in the palette (<kbd>Tab</kbd> switches between history, snippets and templates; "Template-Suche öffnen" in the menu opens it directly). <kbd>Return</kbd> on a template opens a form with one input per field (<kbd>Tab</kbd> moves on, "Abbrechen" or <kbd>Esc</kbd> pastes nothing) and pastes the filled text like any palette entry. Anything that is not a valid field, including a field without a value, stays as written. Templates are stored in their own table and never enter the history, the snippets or the secret handling, and the pasted result is not captured as a new copy. A clipboard field stays empty when the clipboard holds a secret. Database migration 14 adds the table.
- A paste queue fills several fields one after another. The menu item "Warteschlange" shows how many entries are queued and holds "Sequenz-Modus (neue Kopien anhängen)", "Nächsten Eintrag einfügen (⌃⌥N)", "Warteschlange anzeigen …" and "Warteschlange leeren". With the sequence mode on, every copy that is stored is appended to the queue (skipped copies, secrets and ClipKnot's own pastes are not). In the palette <kbd>⌘</kbd><kbd>Return</kbd> puts the selected history or snippet entry at the end of the queue and keeps the palette open; <kbd>Tab</kbd> now also cycles to the queue view, where <kbd>⌥</kbd><kbd>↑</kbd> and <kbd>⌥</kbd><kbd>↓</kbd> reorder the selected entry, <kbd>⌘</kbd><kbd>Delete</kbd> removes it and <kbd>Return</kbd> pastes it. <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> pastes the first queued entry into the app in front and moves on; a short note shows how many are left and says when the queue is empty. Like the palette paste it needs the Accessibility permission; without it the entry is only copied, and the queue still moves on so you can paste it by hand. The queue holds up to 100 entries and lives in memory only: it is gone after a restart, and switching the sequence mode off keeps it.
- <kbd>⌥</kbd><kbd>Return</kbd> in the palette opens the menu "Einfügen mit Filter …" and pastes the selected entry transformed by the chosen filter: Kleinbuchstaben, Grossbuchstaben, Titelschreibweise, Plain Text (strips HTML tags and decodes common entities), URL kodieren, URL dekodieren, Liste als HTML (one `<li>` per line, bullets and numbers dropped), Absatz-Tag (`<p>` per block, `<br>` for single line breaks) and Leerzeichen trimmen. The history entry is not changed. The filters are pure functions that can be chained, which later custom filters will build on.
- The menu item "Aufbewahrung" ("Für immer" by default, "30 Tage", "90 Tage", "365 Tage") deletes history entries whose last copy is older than the chosen period; the background maintenance does it, together with the entity, band and link data of the entries and sessions that become empty. Pinned and starred entries, entries in the bin (they follow their own 30-day undo window), live parked secrets, entries in a pasteboard and snippets are never deleted. Choosing a period that would delete entries first asks with their number; the question comes once per period, and not at all when nothing would be deleted. The choice and the confirmations are saved, a missing or invalid saved value falls back to "Für immer".
- «Erscheinungsbild …» in the menu opens a settings window with light / dark / system, accent colour, text size and row density. The palette, history window, snippet explorer and import window follow the choice without a restart, it is saved with the other settings, and «Zurücksetzen» restores the defaults. Every accent colour keeps at least a 3:1 contrast against the window background in light and dark. The accent colour tints only the type icons in the palette and history window, which turn white in the selected row (not selection, links, buttons or the explorer); the system choice uses the macOS accent colour and falls back to a neutral grey when that colour would have less than 3:1 contrast.
- The menu item "Erfassung" sets how copies are captured: "Leerraum am Rand trimmen" (on by default, as before) switches the trimming of surrounding whitespace off, so a copy is stored and hashed with its leading and trailing spaces and line breaks (line endings are still unified), and "Mindestlänge" (1, 2, 5, 10; default 2) and "Maximallänge" (10 000, 100 000, 1 000 000; default 1 000 000) keep shorter or longer texts out of the history. Lengths count characters after trimming, so an emoji or a letter with a combining mark counts once. A text that is detected as a secret is still handled as a secret when it is outside the length limits. Entries stored earlier are not changed; a missing or invalid saved value falls back to its default.
- Colors and phone numbers are recognised as their own content types. Hex values (#BF5AF2, #fff, with alpha), rgb()/rgba() and hsl()/hsla() values and copies that carry a color on the pasteboard become "Farbe"; international numbers (+41 79 123 45 67, 0041 …) and national numbers with a leading zero and separators (079 123 45 67, 030/123456) become "Telefonnummer". Both have their own icon and can be filtered by type. Plain digit runs, dates, versions, hashes and commit IDs keep their type, and secrets still win. No database migration is needed; copies stored earlier keep their type.
- <kbd>Return</kbd> in the palette pastes the entry into the app that was in front when the palette opened: the palette closes, that app gets the focus back and receives <kbd>⌘</kbd><kbd>V</kbd>. The paste is not captured as a new copy. This needs the Accessibility permission; without it, or when no other app was in front, the entry is only copied and a short note says so. The menu item "Zwischenablage nach dem Einfügen wiederherstellen" (off by default) puts the previous clipboard content back after the paste, unless something else was copied in the meantime. Concealed or transient content (for example a password copied from a password manager) is never put back; the clipboard is left empty instead, and so is text the secret detector flags (for example an API key) even when its source set no marker.
- The snippet explorer colours the text of the selected snippet for shell, SQL and YAML (keywords, strings, numbers, comments, operators, variables and flags, keys), in light and dark appearance. Only the colours change; the copied text stays exactly as shown.
- The snippet explorer checks the syntax of the shown snippet and starts its info line with "✓ Syntax gültig" or "✗ Syntax ungültig:" and a short reason: unclosed quotes and brackets and dangling `|` or `&&` in shell, unclosed strings and parentheses and `UPDATE` without `SET` or `INSERT` without values in SQL, tab or inconsistent indentation and unclosed brackets in YAML. Constructs the check does not understand (shell functions and `case`, dialect-specific SQL, Helm or Jinja templates with `{{` or `{%`, …) get no verdict rather than a wrong one. The snippet is never run. "Neu …" shows the same check while you type and still saves an invalid snippet.
- A snippet can carry a comment. The snippet explorer has a "Kommentar" field under the info line; the comment is saved when you leave the field, trimmed and capped at 2000 characters, and is found by the explorer search and the snippet palette. A secret in a comment is replaced by a placeholder like in the snippet text; a comment that still contains one is refused with "Der Kommentar enthält ein Geheimnis, das nicht entfernt werden konnte." A comment being edited is also saved when the window closes or moves to the background.
- "Neu …" in the snippet explorer adds a snippet by hand: text, language (guessed from the text until you pick one) and an optional comment. The text is anonymised like every other snippet; one that is empty, too large or still contains a secret after anonymising is refused and the sheet says why. A text that matches the shape of an existing snippet joins it as a variant and the explorer says so, and also when that snippet's existing comment was kept instead of the typed one; a snippet you deleted before comes back.

### Changed

- The app is renamed from Clipkeep to ClipKnot, because the old name is shared by many clipboard managers. The bundle identifier is now `li.wuermli.clipknot`, the data lives in `~/Library/Application Support/ClipKnot/clipknot.db`, the release archive is `ClipKnot-<version>.zip` and the Homebrew cask is `clipknot` (it replaces the cask `clipkeep`).
- On the first launch ClipKnot copies the history database and its key from Clipkeep, and the preferences kept outside the database (such as whether Safari addresses are read). The parked secrets are carried over the first time ClipKnot uses them; if the old Keychain item cannot be read then (a declined prompt, a locked keychain), ClipKnot changes nothing, drops a newly copied secret instead of parking it, and tries again the next time it needs the parked secrets, at the latest on the next launch. Files imported in Clipkeep can still be removed with "Import löschen …". The old data is not deleted or changed. If Clipkeep is still running, or the old database cannot be opened with its key (for example after moving to a new Mac), the menu says so and nothing is copied.
- Because of the new bundle identifier, macOS may ask for the Keychain password more than once (the database key and the parked secrets are separate items), and the Accessibility, Automation, notification and launch-at-login approvals have to be granted again.
- Bitwarden notes that Clipkeep marked are still recognised; new notes carry the ClipKnot marker.
- Snippets that differ only in their values (paths, numbers, quoted strings, URLs, IP addresses, hashes; SQL literals; YAML scalar values) are merged into one snippet that keeps every concrete text as a variant. `ls -la ~/a/plugin/` and `ls -la ~/b/prefs/ 2>/dev/null` become one snippet; stderr redirections, fd duplications such as `2>&1` and redirections to `/dev/null` do not count, while the program, flags, pipes and any other redirection (with its target masked) do. Code is never treated as a value: `$( … )`, backticks, process substitution, the argument of `-c`, `-e`, `--command`, `--eval` and `--exec`, the command or script run by `sudo`, `env`, `bash`, `python3` and similar wrappers, and the remote command of `ssh` stay literal, so `sudo ./deploy.sh` and `sudo ./wipe.sh` remain separate snippets. The snippet shows the most recently copied variant, counts the copies of all variants, is found by any variant's text, and deleting it keeps every variant from being collected again. Existing snippets are merged once on the first start after the update. The snippet explorer lists one row per merged snippet with a variant menu that selects which text is shown and copied, and the palette row shows the number of variants.

## [0.2.0] - 2026-11-13

### Added

- Shell, SQL and YAML snippets are collected automatically from your copies, with secrets replaced by placeholders before anything is stored. Copies that capture skips (pause, ignored or password manager apps, ignore rules, Clipkeep's own copies) are never collected, and "Snippets automatisch erfassen" in the menu switches collection off.
- The palette searches snippets too: Control+Option+S opens it in snippet mode, Tab switches between history and snippets, Return copies the snippet and Command+Delete removes it so it is not collected again.
- "Als Snippet speichern" in the history window stores the selected entry as a snippet, anonymised, even when automatic collection would skip it; Clipkeep asks for Shell, SQL or YAML when it cannot tell. "Snippets aus Verlauf übernehmen …" in the menu seeds the collection once from the existing history, imported entries included, using the same anonymiser and filter as automatic collection (ignore rules added after an entry was recorded are not applied again); parked secrets are never read, deleted snippets stay deleted and running it again adds nothing twice.
- "Snippet-Explorer öffnen …" in the menu opens a window with every snippet. It filters by language, topic (the program of a shell command, the first SQL table, the kind or first key of a YAML document, read from the text) and search text, sorts by any column including last use and how often a snippet was captured, shows the full text and copies or deletes the selected snippet. "Snippet-Suche öffnen" opens the snippet palette from the menu, and the menu says when its shortcut ⌃⌥S is taken by another app.
- The Clipkeep logo: the app icon in Finder, Launchpad, dialogs and notifications, the menu bar icon (dimmed while capture is paused) and the README header.

### Fixed

- Transferring parked secrets to Bitwarden no longer asks for the Keychain password every few seconds. All parked secrets now live in one Keychain item, so macOS asks at most once and "Always Allow" covers every secret. Secrets parked by earlier versions are moved over on first use, which can ask once more for items an older build created.
- While unlocking or transferring, a small panel with a spinner appears at the top of the screen the pointer is on, the menu bar item shows the same state and the Bitwarden actions are disabled, so it is clear that something is in progress.

## [0.1.1] - 2026-11-02

### Added

- A GitHub Actions workflow publishes a release when a version tag lands on `main`: it builds and signs the archive, creates the GitHub release and opens the cask pull request in the tap.

### Fixed

- Commands that hang, such as a stuck `bw`, now time out on schedule even when the app is busy with other work.

## [0.1.0] - 2026-11-02

### Added

- Menu-bar app with a launch-at-login toggle.
- Encrypted SQLCipher database with schema and migrations; the key lives in the Keychain.
- Clipboard capture with normalisation, content filters, window title and browser address as context.
- Pause and ignore rules for capture.
- Secret detection (token formats, key/value hints, entropy); detected secrets are parked in the Keychain and replaced by a placeholder, with optional transfer to Bitwarden through the `bw` CLI and a "not a secret" undo.
- Content classifier with entity extraction, and normalised and near-duplicate detection.
- Trigram full-text search with filters.
- Explainable importance score, tiers and opt-in retention; pin, star and undoable delete.
- Sessions grouped by pause, app and context, and topics clustered with TF-IDF and structural signals.
- Global hotkey with a floating search palette, and a history window with day, session and topic views.
- Markdown export of a session, a day or a topic.
- Import of collected text files with preview, secret handling and duplicate detection.
- Background maintenance jobs for sessions, topics and ranking.
- Evaluation harness with a synthetic gold set (`./scripts/eval.sh`).
- "Import löschen …" in the menu deletes the entries of one imported file at once, keeps entries that existed before and offers an undo right after.
- Release script with optional Developer ID signing and notarisation (`./scripts/release.sh`).
- One-click installation of the Bitwarden CLI through Homebrew from the Bitwarden menu, offered only when Homebrew is available.
- Installation without an Apple Developer ID: download with right click → "Open", or `brew install --cask JtheGunner/tap/clipkeep`. `./scripts/release.sh` now also writes a SHA-256 checksum next to the zip.

### Changed

- `bundle-app.sh` signs with a local self-signed certificate when one exists (`./scripts/create-signing-identity.sh`), so rebuilds keep the Keychain approval and the privacy grants. Without it the bundle stays ad-hoc signed.

- Safari tab addresses are read by default; SSH targets are kept out of e-mail detection.
- The clipboard is polled every 250 ms.

### Fixed

- Near-duplicate detection no longer slows down quadratically on many almost identical texts, and CJK text gets a usable fingerprint.
- The menu shows a hint when macOS restricts clipboard reading.
- The import preview warns when secrets take large blocks of text with them.
- The Markdown export runs in the background, and the import reports secrets that could not be parked instead of counting them as saved.
- Imported text files are dated by their structure: entries under a date heading (`2024-03-05`, `5.3.2024`, `5. März 2024`, `March 5, 2024`) get that day, and a file without headings gets one session per block. The preview says which applies.
- The history window can rename, merge and move topics, fetch a parked secret from Bitwarden (copied as concealed and cleared after 60 s) and undo "not a secret".
- An open history window now picks up new copies and changed entries (for example after "Kein Secret" in a notification) and keeps selection and scroll position.
- The "Ignorieren" menu lists ignored apps by name instead of bundle identifier; an app that is not installed still shows its identifier.
