# Manual end-to-end checklist

Automated tests cover the core library. These checks need the real app, real macOS permission
dialogs or a real Bitwarden vault, so they are done by hand before a release.

Menu and dialog labels are quoted as they appear in the app (German).

## How to run

1. Build the bundle: `./scripts/bundle-app.sh`, then `open build/ClipKnot.app`.
2. Use a test Mac user or accept that the clipboard history will contain your test copies.
3. For permission checks, reset the app's grants first: `tccutil reset All li.wuermli.clipknot`.
4. Tick each box; write down any deviation as its own issue and link it here.

A bundle signed ad hoc (the default of `bundle-app.sh`) gets a new signature with every build.
macOS then treats each build as a different app: the Keychain approval and the Accessibility and
Automation grants have to be given again after a rebuild.

Record the macOS version, the app version and the date next to each run.

## 1. First launch and permissions

- [ ] The menu bar icon and the Dock icon appear, and no window opens at launch (also not when the app is started at login).
- [ ] The app has its own menu bar (ClipKnot, Bearbeiten, Darstellung, Fenster) while it is active.
- [ ] The menu bar icon is the ClipKnot logo and reads well in a light and a dark menu bar (it is a template image, so macOS tints it).
- [ ] `build/ClipKnot.app` shows the ClipKnot icon in Finder and Launchpad, and in the dialogs and notifications the app shows.
- [ ] The first launch of a fresh install shows no Keychain prompt, because the app created the key itself. After a rebuild with a different signature the prompt appears once; "Always allow" stops it for that build.
- [ ] The menu bar menu has exactly these entries, each with an icon: Zwischenablage öffnen, Snippets öffnen, Neue Notiz, Alle Notizen anzeigen, Aufnahme pausieren/fortsetzen, Einstellungen, Beenden. Status lines (a capture problem, the clipboard access hint) appear above the quit entry only while they apply.
- [ ] Einstellungen > Allgemein > "Beim Anmelden starten" toggles; after a re-login the app starts.
- [ ] Einstellungen > Allgemein > Systemberechtigungen > Fenstertitel: "Erlauben …" shows the system prompt on the first click and opens Settings on later clicks. Afterwards the row reads "Erlaubt".
- [ ] Einstellungen > Allgemein > Systemberechtigungen > Browser-Adressen asks for each running browser; after a denial the button opens the Automation pane.
- [ ] Denying every optional permission still records copies (without window title or address).

## 1b. Main window

- [ ] Clicking the Dock icon opens the main window with a sidebar (Zwischenablage, Snippets, Notizen, Pasteboards, Templates, Einstellungen) and a placeholder for the selected area. "Zwischenablage öffnen", "Snippets öffnen", "Alle Notizen anzeigen" and "Einstellungen" in the menu bar menu open the window on the matching area.
- [ ] Zwischenablage, Snippets, Notizen, Pasteboards and Templates share one layout: the sidebar with the areas on the far left, the list on top over the full width of the rest, the detail below, and a horizontal divider between them. On a first start (no stored height) the list of Zwischenablage and Snippets takes about 45 % of the window height, the other areas a smaller fixed height. Drag the divider in each area: the list height stays between a minimum and a maximum, the detail keeps a minimum height, and each area remembers its own height after a restart. Making the window short never pushes the detail out of view.
- [ ] Walk through all six areas: hints, counts and secondary lines use the same small size, notes the same medium size, block titles the same bold size, code the same monospaced font; editors and cards (snippet text, template text, import and clipboard detail cards) share one corner radius; the Settings form sits on the same background as the other areas.
- [ ] Snippets, Notizen, Pasteboards and Templates show their list as a table with the same row height, a leading symbol, tile or dot, rounded selection and a quiet header; Zwischenablage is the same table with its day headings ("Heute", …) as lines of their own that cannot be selected. Sort a column in Snippets and change a column width, then restart: both are kept. Each row's icon buttons (rename, delete, window) still work and the Delete key and the context menu act on the right row.
- [ ] Opening the window right after launch shows "Datenbank wird geöffnet …" until the database is open (for example while the Keychain prompt is up), then the area.
- [ ] Each Zwischenablage row has the type icon, swatch or thumbnail, the title with a line under it (characters of a text, hex value of a colour, pixel size of an image once its thumbnail shows, then "angeheftet", "markiert" and "Secret" when they apply), and the columns Entität (the repo, ticket or domain found in the content, "+N" when there are more, empty for plain text) and Kopiert. The table header looks like the one of the Snippets. The date reads like "02.12.2026 13:35" without a comma and follows the region and 12/24-hour settings of macOS (change them in System Settings > General > Language & Region and check that the dates follow). Pin and star an entry: the line under its title shows it. Scroll to the end of the list: more days still load.
- [ ] If the database cannot be opened, the window shows "Zwischenablage nicht verfügbar" with the same problem text the menu bar menu shows.
- [ ] The sidebar reaches the top of the window and contains the close, minimise and zoom buttons; its corners follow the window's, like in System Settings.
- [ ] The window title shows the selected area's name; the sidebar can be hidden and shown with the toolbar button and with Darstellung → Seitenleiste ein- oder ausblenden.
- [ ] ⌘1 to ⌘6 select the areas in sidebar order; ⌘, selects Einstellungen.
- [ ] Closing the window (red button, ⌘W) keeps the app running: the menu bar icon stays and a new copy is still recorded.
- [ ] A click on the Dock icon brings the open window forward; "Zwischenablage öffnen" in the menu bar menu does the same; there is never a second main window.
- [ ] A window minimised into the Dock comes back with a click on the Dock icon and with any area entry of the menu bar menu.
- [ ] After quitting and starting again the window opens on the same area, with the same size and position.
- [ ] Background operation: the app starts without a Dock icon (also when started at login) and no window. Opening the window from the menu bar menu makes the Dock icon and the application menu appear and the window takes focus; ⌘1 to ⌘6, ⌘, and ⌘W work. Closing the window (red button or ⌘W) removes the Dock icon, the menu bar icon stays and a new copy is still recorded.
- [ ] ⌘Q with the window open closes only the window (the app menu entry reads "Fenster schließen"); the Dock icon goes and capture keeps running. With the window closed ⌘Q does nothing.
- [ ] "ClipKnot beenden" in the menu bar menu ends the app; no process remains and the Dock icon is gone. A window minimised into the Dock keeps the Dock icon until it is closed.

- [ ] Title on a cold window: close the main window (red button), then open it from the menu bar menu with "Zwischenablage öffnen" (title "Zwischenablage"), "Snippets öffnen" ("Snippets"), "Alle Notizen anzeigen" ("Notizen") and "Einstellungen" ("Einstellungen"). The title is right at once, never "Untitled". For Templates and Pasteboards, select the area in the sidebar, close the window and reopen it from the menu bar menu: it reopens on that area with its title. Import is a section of the Settings area, so it shows "Einstellungen". Switching areas in the sidebar still changes the title.

## 1c. Templates area

- [ ] The Templates area opens from the sidebar (⌘5); there is no separate templates window any more.
- [ ] The list shows the templates by name; with none stored it reads "Keine Templates". Selecting one fills name and text; "Neues Template" (plus in the toolbar) turns to the new template.
- [ ] Unsaved text is kept: change name and text of a template, click another row or "Neues Template" and come back: both are as you left them, also after switching areas or closing the window. The same holds for a half written new template. While the text differs from the stored one, "Verwerfen" stands next to "Speichern" and the row has the line "Nicht gespeichert"; both go after "Speichern", after "Verwerfen" (which shows the stored template again) and after undoing the change by hand. The palette keeps offering the stored text until "Speichern".
- [ ] "Speichern" (<kbd>⌘</kbd><kbd>S</kbd>) adds a new template or updates the selected one; an empty or too long name or text shows the problem in red and keeps what was typed.
- [ ] The trash button asks "Template löschen?" and removes the template only after "Löschen"; "Abbrechen" keeps it.
- [ ] Snippet detail: below the table the buttons stand on top, the code on the left (syntax status and variant menu above it) and an info column on the right with the cards "Details" (Angelegt, Zuletzt genutzt, Häufigkeit, Herkunft, App), "Einordnung" (Sprache, Thema, Vorschläge, Automatisch) and "Kommentar". The code card takes the free height instead of a fixed one and scrolls; the gap to the bottom equals the gap to the sides. Drag the divider between the parts: the width is remembered. In a narrow and a wide window nothing is cut off. Changing the language or topic, the syntax status, the variants, Bearbeiten, saving a comment and the notices work as before.
- [ ] Note colours: Einstellungen > Notizen > Notizfarben lists the colours you created; "Farbe hinzufügen" adds one (up to 12, then the button is off), the colour well and the name field change it, the trash button deletes it. The new colour is in the colour menu (paint palette button) of a note after the five built-in ones, under its name ("Eigene Farbe" when the name is empty); choosing it paints the note window and the dot in the notes list. A dark colour shows the orange hint about poor readability. Restart: the colours and the notes that use them are kept. Existing notes keep their colour. Recolour or delete a colour while a note with it is open: the note window follows at once. An export or backup writes a note with a custom colour as yellow (the colour is defined on this Mac only). After deleting a colour its notes show yellow; new notes still cycle through the five built-in colours only.
- [ ] Hover shape: in the palette and in every list the hover is as wide and as rounded as the selection, on both sides; a day header of the clipboard list gets no hover; in the light palette hover and keyboard selection are easy to tell apart.
- [ ] Palette hover: in every palette view (clipboard, suggestions, snippets, templates, queue) the row under the mouse pointer is softly highlighted, never more than one row. The highlight leaves with the pointer, follows the row under a resting pointer while scrolling, searching or switching the view, and shows in light and dark mode. The keyboard selection does not move with the mouse, <kbd>Return</kbd> still runs the selected entry, and the larger image preview still appears beside the palette.
- [ ] List hover: in every list of the main window (clipboard, snippets, templates, pasteboards, notes) the whole row under the mouse pointer is softly highlighted, never more than one row per list, in the same look as in the palette. The highlight leaves with the pointer and follows the row under a resting pointer while scrolling, sorting or filtering. It does not change the selection; click, double click, the context menu and the buttons inside a row work as before.
- [ ] Templates saved here show up in the palette (<kbd>Tab</kbd> to the templates view); <kbd>Return</kbd> opens the form: one input per field, the first text field has the focus, <kbd>Tab</kbd> moves on, a choice field is a pop-up, a date field a date picker, a clipboard field is pre-filled (empty when the clipboard holds a secret), "Einfügen" pastes the result and "Abbrechen" or <kbd>Esc</kbd> pastes nothing.

## 1d. Settings area

- [ ] "Einstellungen" in the menu bar menu and ⌘, open the main window on Einstellungen. There is no separate appearance window; limits, retention, permissions, exceptions, the queue and Bitwarden are not in the menu bar menu.
- [ ] The Einstellungen area has its own list on the left with Allgemein, Zwischenablage, Snippets, Notizen, Pasteboards and Vorlagen. Allgemein shows Start, Mitteilungen, "Palette, Kurzbefehle und Filter", Darstellung, Systemberechtigungen, Skript-Schnittstelle, Textdatei importieren, Importe, Export and Sicherung importieren; Zwischenablage shows Einfügen, Erfassung, Aufbewahrung, Ignorieren, Secrets and Bitwarden. Each pane starts at its top.
- [ ] Select a pane, switch to another area and back, then quit and start again: the same pane is selected. On a fresh install it is Allgemein.
- [ ] Snippets, Notizen, Pasteboards and Vorlagen start with the module's switch. Switched off, the pane stays in the list and its other options are greyed out (Snippets: automatic capture and backfill; Notizen: Notizfarben, also the colour wells and name fields); switched on again they show their earlier values.
- [ ] After updating from a version with the single settings page, every setting shows the value it had before.
- [ ] With the window at its smallest size and the main sidebar at its widest, every settings pane scrolls and its buttons stay usable.
- [ ] Every switch and picker takes effect at once and survives a restart: Aufzeichnung pausieren, Beim Anmelden starten, Zwischenablage wiederherstellen, Nächste Einfügung vorschlagen, Sequenz-Modus, the capture limits, Text in Bildern erkennen, Snippets automatisch erfassen, Safari-Kontext lesen. A setting that cannot be saved shows a red line at the top.
- [ ] Aufbewahrung: choosing a period that would delete entries asks first ("N Einträge …"); "Abbrechen" leaves the picker on the old period; "Bereinigen" saves it and the question does not come again for that period. A period that deletes nothing is saved without asking.
- [ ] Systemberechtigungen: the Accessibility and Automation rows show "Erlaubt" or a button that asks; the rows update when the app comes back to the front after changing the permission in System Settings.
- [ ] Secrets: a secret exception is listed with its label; the minus button removes the exception and the clipboard history entry stays. Without exceptions the list says "Keine Ausnahmen".
- [ ] Input labels: "Inhaltsregel" (Ignorieren) and "Text, der kein Secret ist" (Secrets) stand above their fields, the placeholder ("z. B. ^intern-", "Text eingeben") shows inside, typing starts at the left edge, and a click anywhere on the capsule, also on its margin, places the cursor. In the template form of the palette each text field has its name as the label in front and, while empty, as the placeholder inside.
- [ ] Darstellung: mode, accent colour, text size and row density change the palette at once; "Zurücksetzen" restores the defaults and is greyed out on the defaults. The main window itself keeps the system look.
- [ ] The Einstellungen area follows changes made elsewhere (for example the sequence mode count from copying) within a couple of seconds, without losing a text being typed in "Inhaltsregel" (Zwischenablage).

## 1e. Filter editor

- [ ] Einstellungen > Allgemein > "Filter verwalten …" opens the filter window; the list shows the group "Eingebaut" with the built-in filters and, once saved, your own groups; the search field narrows the list by name or shortcut.
- [ ] Selecting a built-in filter shows its step read-only; "Als eigenen Filter kopieren" starts a new filter from it.
- [ ] Adding steps (built-in, Präfix, Suffix, Ersetzen) and reordering them with the arrows changes "After" at once; the "Before" text can be edited.
- [ ] "Speichern" (<kbd>⌘</kbd><kbd>S</kbd>) stores the filter; an empty name, no steps or an empty "Suchen" text shows the problem in red and keeps the input; the delete button asks "Filter löschen?".
- [ ] A shortcut that another filter or a built-in filter (for example "lowercase") uses turns red while typing and is refused on save, naming the holder.
- [ ] "Exportieren …" saves a JSON file; "Importieren …" of that file on a clean database adds the filters again. A text file, a JSON file of another kind, a file with a taken shortcut or a broken filter is rejected with a red message and adds nothing.
- [ ] After a restart the filters are still there, and <kbd>⌥</kbd><kbd>Return</kbd> in the palette lists them below the built-in filters and pastes the entry through the chosen one.

## 1f. Scriptable interface

Run these with the bundle from `./scripts/bundle-app.sh`; the helper is `build/ClipKnot.app/Contents/Helpers/clipknot` (below `clipknot`).

- [ ] The bundle contains an executable `Contents/Helpers/clipknot`.
- [ ] Einstellungen > Allgemein > Skript-Schnittstelle: "Skript-Schnittstelle aktivieren" is off on a fresh install. With it off, `clipknot filters` prints a message on standard error and exits with 3 (`echo $?`), and there is no `~/Library/Application Support/ClipKnot/run/clipknot.sock`.
- [ ] Switch it on: the socket appears, the `run` directory has mode 0700 and the socket 0600 (`ls -ld`, `ls -l`).
- [ ] `clipknot search <word from a recent copy>` lists the entry as `id`, kind, date and preview separated by tabs; `--limit 1` and `--kind text` narrow the list; `--json` prints JSON that `jq` can read.
- [ ] `clipknot get <id>` prints the entry's text; `clipknot get <id> > file` reproduces it byte for byte; `--filter` with a name from `clipknot filters` applies that filter.
- [ ] `echo hello | clipknot add --stdin` prints `added <id>`; running it again prints `duplicate <id>` with the same id. The entry shows up in the clipboard area.
- [ ] `clipknot copy <id>` prints `copied`; <kbd>⌘</kbd><kbd>V</kbd> in a text editor pastes that text, and the clipboard history does not gain a duplicate of the entry.
- [ ] A secret (copy a token) is listed by `search` with its placeholder text only; `clipknot get <id>` and `clipknot copy <id>` for it print an error and exit with 1.
- [ ] A text with control characters (for example `printf 'a\033[31mb' | clipknot add --stdin`, then `clipknot get <id>` and `clipknot search` in the terminal) is shown with `\x1B` instead of changing the terminal's colour.
- [ ] A bad command line (`clipknot`, `clipknot get abc`) prints the usage and exits with 2.
- [ ] Switching the toggle off removes the socket file at once and `clipknot filters` exits with 3; switching it on again restores it.
- [ ] Quitting the app (⌘Q) while the switch is on removes the socket file, and `clipknot filters` exits with 3. After a restart with the switch still on, the socket is back.

## 1g. Actions in the Shortcuts app

Needs a bundle built with Xcode installed, copied to `/Applications` and opened once, so macOS registers its actions. Check once with a local build and once with a release from GitHub.

- [ ] The bundle contains `Contents/Resources/Metadata.appintents`.
- [ ] The Shortcuts app (Kurzbefehle) lists four ClipKnot actions: "Zwischenablage durchsuchen", "Eintrag lesen", "Eintrag hinzufügen" and "Eintrag kopieren", with German parameter names.
- [ ] With "Skript-Schnittstelle aktivieren" off, each of the four actions fails with the message that the interface is switched off, and nothing is added or copied.
- [ ] Switch it on. "Zwischenablage durchsuchen" returns entries whose "ID", "Art", "Kopiert am" and "Vorschau" can be used in later actions; the maximum count defaults to 20 and cannot exceed 100.
- [ ] "Eintrag lesen" with an ID from the search returns the text; with a filter name it returns the filtered text; a filter name spelled differently fails.
- [ ] "Eintrag hinzufügen" returns an ID; the same text again returns the same ID. The entry shows up in the clipboard area.
- [ ] "Eintrag kopieren" puts the text on the clipboard without adding a duplicate to the history.
- [ ] A secret is listed with its placeholder only; reading and copying it fail. No error message shows the input, the search text or the filter name.
- [ ] Adding a secret, or adding while capture is paused, fails with a German message that does not show the text.
- [ ] Quit ClipKnot and run a shortcut: the action succeeds, ClipKnot runs afterwards with its menu bar icon and without a window, and a new copy is captured.
- [ ] After quitting ClipKnot again, `clipknot filters` still exits with 3.

## 1h. Hardened runtime

Automated checks only cover an ad hoc signed sandbox. Run these once with a build signed with the real release identity, as an update over an installed release signed with the same identity.

- [ ] `codesign --display --verbose=2` shows `runtime` in the flags of `ClipKnot.app` and of `Contents/Helpers/clipknot`.
- [ ] The app starts, the clipboard history opens and `clipknot filters` answers while the script interface is on.
- [ ] The database key and a parked secret are read from the Keychain. Write down every prompt that appears.
- [ ] A copy from Safari and from another supported browser records the address of the tab, after the Automation prompt on a fresh grant.
- [ ] <kbd>Return</kbd> in the palette pastes into the app in front (Accessibility). Write down whether the grant had to be given again.
- [ ] Bitwarden: unlocking, transferring a parked secret to a test vault and locking work.
- [ ] Notifications appear for a parked secret (with "Kein Secret") and for a copy.
- [ ] "Beim Anmelden starten" can be switched on and off, and the app starts after a re-login.
- [ ] The global hotkeys open the palette, and the actions run in the Shortcuts app.
- [ ] Unverified so far: can a copy of the app outside `/Applications` with a replaced `SQLCipher.framework` read the Keychain items, or use the Accessibility and Automation grants, with or without a prompt? Use test data only and write down the answer.

## 2. Clipboard access (macOS 15.4 and later)

Settings → Privacy & Security → Paste from Other Apps → ClipKnot. Only macOS versions that offer this setting can run this section; if it is missing, note the macOS version and skip the section.

- [ ] "Allow": copies are recorded, no hint in the menu or in the Einstellungen area.
- [ ] "Ask": the menu and the Einstellungen area (Allgemein > Systemberechtigungen) show the hint about the per-read question; copying still works or the hint explains why not.
- [ ] "Deny": the menu and the Einstellungen area show the "Lesen verboten" hint; clicking it opens System Settings (in the menu it opens Einstellungen > Allgemein, also when another settings pane was selected last).
- [ ] Switching the setting back to "Allow" removes the hint the next time the menu opens and the area refreshes.

## 3. Capture

- [ ] Copying text from Safari, Chrome, a terminal and an editor creates entries with the right source app.
- [ ] Window title and address are recorded where the permissions are granted.
- [ ] "Aufnahme pausieren" in the menu or the switch "Aufzeichnung pausieren" under Einstellungen > Allgemein stops capture, the menu bar logo is dimmed (also when switched in the area), "Aufnahme fortsetzen" resumes it and the logo is back to full strength.
- [ ] Einstellungen > Snippets > "Snippets automatisch erfassen" is on by default. With it on, copying a shell command, a SQL statement or a YAML block adds a snippet (secrets shown as placeholders, never the value); with it off, or while capture is paused, nothing is added. The choice survives a restart.
- [ ] Copying `ls -la /tmp/a/`, then `ls -la /tmp/b/ 2>/dev/null` gives one snippet, not two: the palette shows `ls -la /tmp/b/ 2>/dev/null` with a count of 2×, and searching `/a/` or `/b/` finds that one snippet. Copying `ls -l /tmp/a/` (other flags) adds a separate snippet. After removing the merged snippet with <kbd>⌘</kbd><kbd>⌫</kbd>, copying either text does not bring it back. Snippets collected by an earlier version that differ only in such values appear merged after the first start.
- [ ] Einstellungen > Snippets > "Snippets aus der Zwischenablage übernehmen …" asks for confirmation first; "Abbrechen" changes nothing. After "Übernehmen" the row shows a spinner and "Snippets werden übernommen …" until a line reports how many entries were checked and how many snippets were added (counts only, no text). Parked secrets are not taken over, a snippet removed in the palette does not come back, and running it a second time reports 0 new snippets without raising any snippet's count. The clipboard history itself is unchanged.
- [ ] Adding a snippet by hand with the text `DB_PASSWORD="Fake0 pass phrase" ./run.sh` stores `DB_PASSWORD="<VALUE>" ./run.sh`; no part of the value shows in the list, the detail or the search.
- [ ] Einstellungen > Snippets > "Reste von Passwörtern bereinigen …" with no affected snippet reports "Keine Reste gefunden." With a snippet from an earlier version such as `DB_PASSWORD="<VALUE> pass phrase"` it first asks, naming the number of affected snippets and that this cannot be undone; "Abbrechen" changes nothing, "Bereinigen" leaves `DB_PASSWORD="<VALUE>"`, deletes no snippet and reports the number cleaned.
- [ ] Einstellungen > Zwischenablage > Ignorieren > "App ignorieren …" lists the running apps; choosing one stops recording from it and the app appears in the list; its minus button resumes.
- [ ] A content rule typed into "Inhaltsregel" and added skips matching copies; an invalid pattern shows "Der reguläre Ausdruck ist ungültig." and the field keeps its text; the minus button removes a rule.
- [ ] Einstellungen > Zwischenablage > Erfassung > "Leerraum am Rand trimmen" is on by default. With it on, copying `  text  ` stores `text`; switch it off and copy `  other  `: the entry keeps its spaces. Copying the same text twice gives one entry with a count of 2× in both modes. The choice survives a restart.
- [ ] Einstellungen > Zwischenablage > Erfassung > "Mindestlänge" offers 1, 2, 5 and 10 Zeichen (2 by default). After choosing 5, copying `abcd` records nothing and `abcde` is recorded; the choice survives a restart.
- [ ] Einstellungen > Zwischenablage > Erfassung > "Maximallänge" offers 10 000, 100 000 and 1 000 000 Zeichen (1 000 000 by default). After choosing 10 000, a copy of more than 10 000 characters is not recorded and one of exactly 10 000 is; the choice survives a restart.
- [ ] With "Mindestlänge" raised to 10, copying a token shorter than that which is detected as a secret is still handled as a secret ("Secret gesichert"), not dropped silently.

## 4. Secrets and notifications

- [ ] The first secret copy asks for notification permission.
- [ ] Copying a token or private key shows "Secret gesichert" and the clipboard history shows only a placeholder.
- [ ] The "Kein Secret" action works from the notification without a prompt, as long as the Mac is unlocked, and the text is then stored normally. The clipboard area shows it within a few seconds.
- [ ] After the undo window has passed, "Rückgängig nicht mehr möglich" appears.
- [ ] Einstellungen > Zwischenablage > Secrets lists the exception; removing it parks the next copy again.
- [ ] With notifications denied, secrets are still parked and nothing breaks.

## 4a. Copy notifications

Run these with a bundled app; `swift run` has no notifications.

- [ ] Clipboard area: double click, "Kopieren" in the context menu and the "Kopieren" button each show "In die Zwischenablage kopiert" with the kind of the entry (for example "Link" or "Bild"), never its content, also while ClipKnot is in front.
- [ ] Snippets area: double click, context menu, "Kopieren" and <kbd>⌘</kbd><kbd>⇧</kbd><kbd>C</kbd> show it with "Snippet". A double click on a note shows it with "Notiz".
- [ ] `clipknot copy <id>` and the "Eintrag kopieren" action show it, also with the main window closed and when the action had to start ClipKnot.
- [ ] A parked secret, an empty note, `clipknot copy` with an unknown id or a secret, and a failing action show nothing.
- [ ] Palette <kbd>Return</kbd>, the paste shortcuts and <kbd>⌘</kbd><kbd>C</kbd> on selected text show nothing.
- [ ] Several copies in quick succession leave one notification in the Notification Center; it disappears a few seconds after the last one.
- [ ] Einstellungen > Allgemein > Mitteilungen: "Beim Kopieren benachrichtigen" is on by default; switched off, no copy shows a notification (also `clipknot copy`), secret notifications still appear, and the choice survives a restart.
- [ ] With notifications denied in System Settings, copying works unchanged and "Mitteilungsberechtigung" shows "Nicht erlaubt: Systemeinstellungen öffnen …", which opens the notification settings. After allowing it and returning to ClipKnot the row shows "Erlaubt".

## 5. Hotkey and palette

- [ ] <kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd> opens the palette from any app.
- [ ] Palette rows start with the same type icon as the clipboard history list; the selected row is a rounded highlight. Light and dark appearance both look right.
- [ ] Rows of text, link, colour and image entries are equally tall in the clipboard list, the palette and a pasteboard; icons, swatches and thumbnails fill the same square and the text starts at the same x position. Icon and text block are vertically centred.
- [ ] Typing searches the clipboard history, arrow keys choose an entry, Escape closes the palette.
- [ ] When another app owns the shortcut, the Kurzbefehle window marks it as taken and Einstellungen > Allgemein > "Suchpalette öffnen" still opens the palette.
- [ ] <kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd> opens the palette from any app directly in snippet mode, with the placeholder "Snippets durchsuchen …". Pressing it again closes the palette; pressing <kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd> instead switches to the clipboard history.
- [ ] With the palette open, <kbd>Tab</kbd> cycles clipboard history, suggestions, snippets, templates and the paste queue (section 5c) and keeps the typed query. The switcher shows all five segments without cut-off labels.
- [ ] With an empty query the clipboard history lists entries by latest copy only: no "Vorschlag" row on top, and a pinned older entry stays at its place (still saying "angeheftet").
- [ ] One <kbd>Tab</kbd> from the clipboard history opens "Vorschläge": suggestions (with "Vorschlag: …" reasons) first, then pinned entries, then favourites (starred in the clipboard area), no entry twice. Typing there searches the whole clipboard history like the history mode, including `@Name`.
- [ ] In "Vorschläge" <kbd>Return</kbd>, a click, <kbd>⌥</kbd><kbd>Return</kbd>, <kbd>⌘</kbd><kbd>Return</kbd>, the image preview and pasting formatted text or images behave as in the clipboard history, and <kbd>⌘</kbd><kbd>⌫</kbd> only deletes query text.
- [ ] Close the palette in "Vorschläge" (or any other mode) and press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd>: it opens on the clipboard history. Pressing the shortcut while "Vorschläge" is shown switches to the clipboard history.
- [ ] Snippet rows show the first line as title and "age · Shell/SQL/YAML · count×" below it; an empty query lists the most recently copied snippets first. With no snippets the list is empty and nothing breaks.
- [ ] <kbd>Return</kbd> on a snippet pastes it (see section 5b) and closes the palette; the paste does not appear as a new clipboard history entry and does not raise the snippet's count.
- [ ] In snippet mode <kbd>⌘</kbd><kbd>⌫</kbd> removes the selected snippet without touching the query, and copying the same text again does not bring it back. In clipboard history mode <kbd>⌘</kbd><kbd>⌫</kbd> still deletes the query text.
- [ ] When another app owns <kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd>, <kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd> still opens the palette and Tab still reaches the snippets.

## 5b. Pasting from the palette

Needs the Accessibility permission for the ClipKnot build under test (Einstellungen > Allgemein > Systemberechtigungen).

- [ ] With the permission granted: open a text editor, put the cursor in a document, press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd>, choose an entry with the arrow keys and press <kbd>Return</kbd>. The palette closes and the entry's text appears at the cursor of the editor, which is the front app again.
- [ ] Same with a mouse click on a row, and from snippet mode (<kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd>).
- [ ] The paste works after switching to another app first (it goes to the app that was in front when the palette opened).
- [ ] The paste does not appear as a new clipboard history entry and does not raise a snippet's count.
- [ ] "Zwischenablage nach dem Einfügen wiederherstellen" is unchecked by default. Unchecked: after pasting, the pasted text is on the clipboard.
- [ ] Checked: copy "ALT" in the editor, paste another entry from the palette, then paste with <kbd>⌘</kbd><kbd>V</kbd> a moment later: "ALT" appears, and the clipboard history shows no extra entry. The choice survives a restart.
- [ ] Checked, and the previous clipboard content is a password copied from a password manager (or a ClipKnot secret): after the paste and the restore the clipboard is empty, and <kbd>⌘</kbd><kbd>V</kbd> pastes nothing. The password is never put back as a normal clipboard item.
- [ ] Checked, and the previous clipboard content is an API key copied from a plain text editor (no password manager): after the paste and the restore the clipboard is empty.
- [ ] Checked, and something else is copied within half a second after the paste: that copy stays on the clipboard and is not overwritten.
- [ ] Checked: copy "ALT", then press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>P</kbd> twice in quick succession, and again <kbd>⌃</kbd><kbd>⌥</kbd><kbd>P</kbd> directly followed by <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> (with an entry in the queue): a moment later <kbd>⌘</kbd><kbd>V</kbd> pastes "ALT" both times.
- [ ] Without the permission (remove ClipKnot under Privacy & Security → Accessibility): <kbd>Return</kbd> only copies, the palette closes and a short note "Nur kopiert – zum Einfügen Bedienungshilfen unter Einstellungen erlauben." appears at the bottom of the screen; <kbd>⌘</kbd><kbd>V</kbd> then pastes the entry by hand.
- [ ] With only a ClipKnot window in front (for example the main window) when the palette opens, <kbd>Return</kbd> only copies and the note "Nur kopiert – keine andere App im Vordergrund." appears.
- [ ] "Nächste Einfügung vorschlagen" is checked by default. Paste entry A and then entry B into one app from the palette on three separate occasions, paste A once more, reopen the palette within half an hour and press <kbd>Tab</kbd>: in "Vorschläge" B stands at the top with the subtitle "Vorschlag: Folge · …", and A itself is not suggested.
- [ ] Open the palette over an app you often paste the same entry into and press <kbd>Tab</kbd>: that entry shows "Vorschlag: Ziel-App". Typing a query replaces the suggestions with the normal results, and an entry is never listed twice.
- [ ] Unchecking "Nächste Einfügung vorschlagen" removes every "Vorschlag" row ("Vorschläge" then shows pinned entries and favourites only), and pasting from the palette no longer logs anything. The choice survives a restart.

## 5c. Paste queue

Needs the Accessibility permission, like section 5b. Uses a web form or a text editor with several fields or lines.

- [ ] Einstellungen > Zwischenablage > Einfügen shows "Warteschlange: leer" while the queue is empty, a "Sequenz-Modus" switch, "Warteschlange anzeigen …" and "Warteschlange leeren" (the latter greyed out when the queue is empty). The menu bar menu has no queue entry any more; <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> still pastes the next entry.
- [ ] With "Sequenz-Modus" on, copy three different texts: the area shows "Warteschlange: 3 Einträge" within a couple of seconds. With it off, a further copy does not change the count.
- [ ] Place the cursor in the first form field and press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd>: the first copied text is pasted and a note says "Eingefügt – noch 2 in der Warteschlange." Click into the next field and press it again: the second text follows, then the third with "Eingefügt – die Warteschlange ist leer."
- [ ] A fourth press says "Die Warteschlange ist leer." and pastes nothing.
- [ ] The pasted texts do not appear as new clipboard history entries and are not appended to the queue again.
- [ ] In the palette (<kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd>) <kbd>⌘</kbd><kbd>Return</kbd> on an entry adds it to the queue, keeps the palette open and shows "In die Warteschlange gelegt (n)." It works in snippet mode too.
- [ ] <kbd>Tab</kbd> cycles clipboard history, suggestions, snippets, templates and the queue. In the queue view the entries are listed in paste order ("Nr. 1 · als Nächstes", "Nr. 2", …); <kbd>⌥</kbd><kbd>↑</kbd> / <kbd>⌥</kbd><kbd>↓</kbd> move the selected entry and the next press of <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> pastes the new first entry; <kbd>⌘</kbd><kbd>⌫</kbd> removes the selected entry; typing does not filter the list.
- [ ] "Warteschlange leeren" empties the queue and the area shows "leer"; the sequence mode stays as it was. "Warteschlange anzeigen …" opens the palette on the queue.
- [ ] A secret (for example an API key) or a copy from a password manager is not appended to the queue in sequence mode.
- [ ] Without the Accessibility permission <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> only copies the first entry ("Nur kopiert – …") and the queue moves on.
- [ ] After a restart of ClipKnot the queue is empty and the sequence mode is off.

## 5d. Shortcuts

Needs the Accessibility permission for the paste steps, like section 5b.

- [ ] Copy "eins", then "zwei", then "drei". With the cursor in a text field press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>P</kbd>: "zwei" is pasted and the pasteboard clipboard history gets no new entry. Pressing it again pastes "zwei" again.
- [ ] With a clipboard history of one entry <kbd>⌃</kbd><kbd>⌥</kbd><kbd>P</kbd> says "Es gibt kein vorheriges Element." and pastes nothing. A previous image entry is pasted as an image; formatted text keeps its formatting.
- [ ] Before any filter was used, <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd> says "Noch kein Filter benutzt – …". After <kbd>⌥</kbd><kbd>Return</kbd> with "Grossbuchstaben" in the palette, <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd> pastes the newest entry in capitals; after a restart it still does. Picking another filter changes what it applies. With an image as the newest entry it says "Filter gelten nicht für Bilder."
- [ ] Create a custom filter with the shortcut "Bg" (suffix "!"). In the palette press <kbd>⌥</kbd><kbd>Return</kbd>, choose "Kürzel eingeben …", type "bG": the selected entry is pasted with "!" appended. Typing "nope" pastes nothing and shows "Kein Filter mit dem Kürzel «nope»." Cancel pastes nothing.
- [ ] After that, <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd> pastes the newest entry with "!" appended, also after a restart and after renaming the filter. After deleting the filter it says "Der zuletzt benutzte Filter existiert nicht mehr." A filter that would exceed the size limits shows "Filter abgebrochen: …" and pastes nothing.
- [ ] <kbd>⌃</kbd><kbd>⌥</kbd><kbd>P</kbd> pastes the previous clipboard history entry and <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd> the current one with the last filter; the menu bar menu has no entries for them. When another app owns a combination, the Kurzbefehle window marks it as taken.
- [ ] Einstellungen > Allgemein > "Kurzbefehle …" opens a window with all six actions. Clicking one shows "Taste drücken …"; pressing ⌃⌥B sets it and it triggers the action; the old combination does nothing. Esc cancels.
- [ ] Assigning a combination another action uses (for example ⌃⌥V to the note shortcut) shows "Der Kurzbefehl ist schon für «Suchpalette öffnen» belegt." and changes nothing. A key without ⌃/⌘ and ⌘Space are refused with a message too. A combination another app holds shows "Eine andere App nutzt diesen Kurzbefehl schon." and the old one stays.
- [ ] While recording the note shortcut, press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd>: the message "Der Kurzbefehl ist schon für «Suchpalette öffnen» belegt." appears, the palette does not open, recording ends and nothing changes. Recording again and pressing <kbd>⌃</kbd><kbd>⌥</kbd><kbd>K</kbd>, its own combination, ends recording without a message and creates no note. Afterwards both shortcuts run their actions as before.
- [ ] While recording, leave the window (click another window or switch to another app): recording ends without a message and the button shows the old combination. Back in the window nothing is being recorded, and the shortcuts run their actions; the same holds after closing the window while recording.
- [ ] The changed combinations survive a restart. "Zurücksetzen" restores ⌃⌥V, S, N, K, P and F.

## 5a. Snippets area

- [ ] "Snippets öffnen" in the menu bar menu opens the main window on Snippets. The search palette and its snippet and template modes open with their shortcuts (<kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd>, <kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd>, <kbd>Tab</kbd>); the snippet settings are under Einstellungen > Snippets.
- [ ] <kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd> opens the palette in snippet mode.
- [ ] "Snippets öffnen …" opens the main window on Snippets (⌘2 does too) and the table lists every snippet with the columns Snippet, Sprache, Thema, Zuletzt genutzt, Angelegt and Häufigkeit; the count under the table reads "N Snippets". The table sits over the full width with the selected snippet below it, all columns (also Sprache) visible; dragging the divider between them changes the table height within limits (table and detail keep a minimum height) and the height is still there after a restart. Light and dark appearance both look right.
- [ ] Clicking a column header sorts by it and a second click reverses it (Snippet, Sprache and Thema start A to Z, Zuletzt genutzt and Häufigkeit start newest or most first); a snippet without a topic stays at the end of a Thema sort.
- [ ] The language and topic pop-ups in the toolbar limit the list to the chosen language or topic and the topic pop-up then lists only that language's topics with their counts; the toolbar search field narrows the list by text and topic as you type, and the count reads "N von M Snippets".
- [ ] Topic list in the Snippets toolbar: with at least eight topics, shrink the window to a small height and drag it so the Thema button sits low in the window. The list opens directly under the button, stays inside the window (it scrolls instead of growing past the edge) and shows the search field "Themen durchsuchen". <kbd>↓</kbd>/<kbd>↑</kbd> move the highlight, <kbd>Return</kbd> picks it, "Alle Themen" clears the filter, <kbd>Esc</kbd> closes the list. With fewer than eight topics there is no search field and the same keys work without clicking first.
- [ ] Selecting a snippet shows its full text and a line with language, topic, created, last used, origin and source app. "Kopieren" and a double click and the context menu put it on the clipboard without adding a clipboard history entry.
- [ ] Narrowing the filters so the selected snippet disappears leaves nothing selected (the text area is empty and "Kopieren" and "Löschen …" are disabled) instead of selecting another snippet; relaxing the filters afterwards removes the "Kein Snippet passt zu den Filtern." message.
- [ ] After copying `ls -la /tmp/a/` and `ls -la /tmp/b/ 2>/dev/null`, the table lists one row for them, the info line says "2 Varianten" and a variant menu appears next to it. Choosing a variant shows exactly that text in the text area and "Kopieren" puts that same text on the clipboard; selecting another snippet and back resets the menu to the first entry. A snippet with one text shows no menu. The search field finds the row by the text of any variant, and the palette row reads "… · 2 Varianten".
- [ ] The plus button "Snippet hinzufügen" opens a sheet with Text, Sprache, Kommentar, "Speichern" and "Abbrechen"; no second sheet opens while it is showing. Return in the text adds a new line, <kbd>⌘</kbd><kbd>↩</kbd> saves, <kbd>Esc</kbd> cancels. Typing `SELECT 1;` switches Sprache to SQL until a language is picked by hand; after that it stays.
- [ ] Saving an empty text shows "Der Text ist leer." and keeps the sheet open; a text over the size limit shows "Der Text ist zu gross für ein Snippet."; a text with a secret (for example an API key) is saved with a placeholder instead of the value. A new snippet is selected in the list (filters cleared) and its info line says "von Hand hinzugefügt".
- [ ] With `ls -la /tmp/a/` already collected, adding `ls -la /tmp/b/` by hand joins it: "2 Varianten" and the line "Zu einem bestehenden Snippet hinzugefügt."; an existing comment is kept. Adding a snippet that was deleted before brings it back.
- [ ] With `ls -la /tmp/a/` collected and commented "erste Notiz", adding `ls -la /tmp/c/` by hand with the comment "zweite Notiz" joins it with the line "Zu einem bestehenden Snippet hinzugefügt. Der bestehende Kommentar wurde beibehalten." and the comment stays "erste Notiz". In the plus button, a comment holding an API key is saved with a placeholder; one the anonymiser cannot clean shows "Der Kommentar enthält ein Geheimnis, das nicht entfernt werden konnte." and nothing is saved.
- [ ] "Kommentar" field: type a comment, then press Tab, press Return, or click another row: each time it is saved, and the search field and the snippet palette find the snippet by it. Clearing the field and leaving it removes the comment. A pasted comment longer than 2000 characters is cut to 2000. Typing a comment and closing the window without leaving the field keeps it (reopen the Snippets area and check); so does switching to another app mid-edit. A comment with an API key is stored with a placeholder (for example `<GITHUB_TOKEN>`), and one with a secret that cannot be removed shows "Der Kommentar enthält ein Geheimnis, das nicht entfernt werden konnte." with the typed text still in the field.
- [ ] A refused comment is not lost: type one with a secret that cannot be removed and click another snippet. The other snippet shows its own comment and the message ends with "Der Entwurf bleibt beim vorherigen Snippet.". Going back shows the draft and its message, also after a filter hid the snippet, after "Snippet hinzufügen" and after "Zum vorhandenen Snippet". Fixing the text saves it; emptying the field or deleting the snippet drops the draft. After quitting (confirm the question) and starting again the draft is gone.
- [ ] Giving up a held draft: save the comment "alt", then change it to one with a secret that cannot be removed and click outside the field. A "Verwerfen" button appears at the comment field. It shows "alt" again, the message and the button go, and "alt" is still stored after a restart. The button is not there while no draft is held.
- [ ] Delete a snippet with a refused comment from the snippet palette (not in the area), then quit: the question does not count that comment.
- [ ] Open the Snippets area in light and in dark appearance (System Settings > Appearance, with the window open). A shell snippet such as `grep -rn "foo" $HOME # note` shows the command, `-rn`, `$HOME`, the string and the comment in different, readable colours; a SQL snippet colours keywords, strings, numbers and `--` comments; a YAML snippet colours keys, numbers and comments. Switching appearance recolours the text. "Kopieren" pastes the exact text shown, and the text cannot be edited.
- [ ] Every Sprache menu (toolbar filter, add sheet, detail "Einordnung", context menu "Sprache ändern", sheet of "Als Snippet speichern") lists Shell, SQL, YAML, JSON and Klartext, a divider and then the other languages from A to Z; with the menu open, typing a name jumps to it and the whole list is reachable in a small window. The toolbar filter also has "Alle Sprachen" on top.
- [ ] Add snippets in several of the other languages (at least HTML, SCSS, JavaScript, Python, PHP, HCL (Terraform), Dockerfile, Markdown and TOML): keywords, strings, comments and keys or variables are coloured in light and dark appearance, Klartext stays uncoloured, none of them shows a syntax check, and "Kopieren" pastes the exact text. In the table the tile shows a short code and the column Sprache shows "HCL (Terraform)" in full. Export a backup and import it into an empty sandbox: language and text are kept.
- [ ] The info line of `ls -la | grep foo` starts with "✓ Syntax gültig"; a snippet `echo "abc` (shell), `SELECT id FROM t WHERE (a = 1` (SQL), `a: [1, 2` (YAML) or `{"a": 1,}` (JSON) starts with "✗ Syntax ungültig: …" and a short reason; a shell function such as `f() { echo a; }` shows no check at all. With variants, choosing another variant updates the check for that text. In the add sheet the same line appears under the text and changes as you type or switch Sprache; "Speichern" still saves a snippet marked invalid.
- [ ] "Löschen …" asks first; after confirming the snippet is gone, copying the same text again does not bring it back.
- [ ] <kbd>⌫</kbd> with a snippet selected in the list asks "Snippet löschen?"; "Abbrechen" or <kbd>Esc</kbd> keeps it, "Löschen" removes it. Holding the key opens one question and deletes nothing. Without a selection nothing happens. With the cursor in the search field, the "Kommentar" field or the text editor ("Bearbeiten"), <kbd>⌫</kbd> deletes characters only and no question appears.
- [ ] A snippet captured while the window is open appears after clicking out of and back into the window. With no snippets the window says so instead of showing an empty table.

## 6. Clipboard area

- [ ] "Zwischenablage öffnen …" opens the main window on Zwischenablage (⌘1 does too). The entry list sits on top over the full width, grouped under day headings ("Heute", "Gestern", then dates), and the detail view with the entry and its context below it. There is no second column next to the list. No separate clipboard history window exists any more.
- [ ] The toolbar offers the filters "Tag", "Entitäten", "Thema" and "Pasteboards" and the search field. "Tag" lists every day on which an entry was copied (a session that runs past midnight offers both days; a day whose entries are all deleted is not offered), however old, newest first under month headings (with their session count; on a long history the menu scrolls); choosing one shows only the entries copied that day and the header above the list names the day and its sessions. "Thema" shows only entries from sessions of that topic and the header names the topic and its terms. Day, topic, entity and pasteboard filters combine, and the search looks inside them. Choosing an entity shows only the entries in which it was recognised, also when scrolling loads further entries, and "Alle Entitäten" brings the others back; the entity menu has a tooltip. The entity filter also narrows the days and topics on offer; a chosen day or topic that is no longer offered is dropped. An export still writes the whole chosen day or topic.
- [ ] A search shows its hits in one list without day headings, most relevant first; clearing the search brings the day headings back.
- [ ] Both dividers can be dragged: the horizontal one between the entry list and the detail (the list height stays within limits, the detail keeps a minimum height and the height is still there after a restart), and the vertical one inside the detail between the copied text and the details of the copy (both parts keep a minimum width, the position is remembered). Neither pane collapses to nothing.
- [ ] Every row of the entry list starts with an icon for its type (text, link, e-mail, path, command, JSON, stacktrace, code, number, color, phone number, secret). Hovering the icon shows the type name. Icons look right in light and dark appearance (they use the system accent colour).
- [ ] Selecting an entry shows its text and the importance breakdown. The list and the detail text keep a visible height when the window is resized.
- [ ] The details below the entry text are headed sections "Kopierverlauf" (copy count, times, recognised entities), "Quelle" (app, window, URL of each copy) and "Wichtigkeit" (score), each with an icon and colour, and there is a visible gap between the text card and them. The details stand to the right of the text card; make the detail wide: the sections sit side by side inside it; narrow it: they stack. Every line of the former text block is still shown.
- [ ] Copy, pin, star and delete work; the undo restores a deleted entry.
- [ ] <kbd>⌫</kbd> with an entry selected in the list deletes it at once, without a question, and "Löschen rückgängig" restores it. Holding the key deletes that one entry only. Without a selection nothing happens. With the cursor in the search field, <kbd>⌫</kbd> deletes characters only.
- [ ] Double click on an entry copies that entry, also when another one was selected before: a formatted text pastes with its formatting (into TextEdit), an image pastes as an image, a parked secret and a day heading leave the clipboard unchanged. No new history entry appears.
- [ ] "Als Snippet speichern" on a SQL statement stores it as a SQL snippet and the header reads "Als Snippet gespeichert."; the snippet appears in the palette's snippet mode. On a short text like `ls` a sheet with a Sprache menu (Shell preselected) asks for the language; "Speichern" stores the snippet in it, "Abbrechen" or <kbd>Esc</kbd> stores nothing. A snippet removed in the palette can be saved again this way. The button is disabled for a parked secret, and the clipboard history entry stays unchanged.
- [ ] Search inside the area finds entries by substring; it looks inside the filtered day, topic, entity and pasteboard, or everywhere with "Alle Tage", "Alle Themen", "Alle Entitäten" and "Alle Pasteboards". Try it with a search of one or two characters and a longer one. Leaving the area and coming back starts with an empty search.
- [ ] Scroll the entry list to the end of a long clipboard history: further entries load without the selection jumping.
- [ ] A copy made while the area is open shows up within a few seconds without losing the selected entry or the scroll position. While a search text is typed the lists stay as they are. With more than 200 rows loaded (scroll to the end at least once, select an entry beyond row 200), copy something in another app: all loaded rows stay, the same entry stays selected with its detail, the list does not jump back to the top, and scrolling to the end still loads further entries without gaps or duplicates.
- [ ] The arrow keys move through the entry list across the day headings.
- [ ] The "Thema" menu (among the buttons above the detail and in the context menu of an entry) acts on the session and topic of that entry. "Thema umbenennen …" renames the topic (an empty name restores the automatic label) and "Mit anderem Thema zusammenführen …" moves all its sessions into the chosen topic; a topic filter on the merged topic is dropped.
- [ ] The same menu: "Session in anderes Thema verschieben …" and "Eigenes Thema aus der Session machen" work; a manual change is not undone by the next rebuild of the topics. On an entry without a topic the menu says so in the header instead of doing nothing silently.
- [ ] A parked secret shows "Aus Bitwarden abrufen": the value lands in the clipboard, is not recorded again, is skipped by a clipboard manager and is cleared after 60 seconds unless something else was copied.
- [ ] Fetch a secret and quit ClipKnot (menu bar item) within 60 seconds: <kbd>⌘</kbd><kbd>V</kbd> pastes nothing. Copy something else after fetching and then quit: that copy is still on the clipboard.
- [ ] With Bitwarden locked, without the CLI or offline, the header above the entries explains it instead of failing silently.
- [ ] "Kein Secret" in the window asks for confirmation and restores the entry as a normal one.
- [ ] "Exportieren …" asks for a folder (greyed out unless exactly one of the day and topic filters is set), writes a Markdown file for the filtered day or topic and shows it in the Finder; the window stays responsive during a large export; parked secrets are not in the file.

## 6a. Paging, snippet editing, previews and help

- [ ] Clipboard area: make the window narrow. The buttons above the entry (Kopieren, Anheften, Markieren, Pasteboard, Als Snippet speichern, …) wrap onto further lines and none is cut off or needs scrolling; widening the window brings them back onto one line.
- [ ] Right-click an entry in the clipboard list that is not the selected one: the menu shows the same actions as the buttons ("Anheften" or "Lösen" and "Markieren" or "Markierung entfernen" for that entry), the entry becomes the selected one when an action is used, and the action acts on it. Over empty space there is no menu.
- [ ] An image entry shows "Als Datei speichern …" (buttons and context menu), other entries do not. It opens a save dialog named "Bild.png" (or ".tiff"), and the saved file opens as the same image. Cancelling writes nothing; a failed save says so in the header above the entries.
- [ ] Snippets area: the buttons (Bearbeiten, Löschen …, Kopieren) stand above the text of the selected snippet, wrap when the area is narrow, and the context menu of a snippet row offers Kopieren, Bearbeiten and Löschen …. "Bearbeiten" from the menu on a row that was not selected opens the editor on that snippet.

- [ ] With more than 200 clipboard entries in a list (all, a day, a search or a pasteboard filter), the list first holds 200 rows; scrolling to the end loads the next 200 (the selected row stays selected) until none are left. There is no "Zeigt die ersten 200 Treffer" note.
- [ ] Snippets area: a snippet with several variants shows its count with a stacked-squares icon in the "Varianten" column; a snippet with one text shows nothing there.
- [ ] "Bearbeiten" turns the text area into an editor; "Speichern" (⌘S) stores the new text of the shown variant, "Abbrechen" (Esc) drops it. Picking another snippet or variant leaves the editor. An empty text, a text with a secret that cannot be removed, a text equal to another variant, and (with several variants) a text with a very different structure are refused with a message in red and keep the editor open. The search finds the new text, not the old one.
- [ ] With `ls -la /tmp/a/` and `ls -la /tmp/b/` collected as variants, choose the older one: a double click on the selected row and "Kopieren" in its context menu copy that one, and "Bearbeiten" in the context menu opens it. While editing, switch to another app, copy `ls -la /tmp/c/`, return and press "Speichern": only the edited variant changes and the new one stays as copied.
- [ ] Pasteboards area: the upper table has the columns Pasteboard, Einträge ("3×") and Angelegt, and a click on a header sorts it (name ascending first; equal values keep the name order); the sort and the column widths are still there after a relaunch. The lower table has the columns Inhalt, Entität, Kürzel and Hinzugefügt like the clipboard table: an image entry shows its thumbnail and, under its title, its pixel size, a colour entry its swatch and hex value, a text its characters, other entries their type icon; the entity is the repo, ticket or domain found in the content. A pasteboard without entries shows "Keine Einträge", no selection shows "Kein Pasteboard gewählt".
- [ ] Notes area: select a note that is not open as a window and press "Als schwebende Notiz lösen" (toolbar): the note opens as a sticky note, the area shows "Als Fenster geöffnet" for it, and it is open again after a restart. The button is disabled for a note that already is a window and while nothing is selected.
- [ ] Palette: with the mouse over an image row, a larger preview appears to the left of the palette (to the right when the screen has no room on the left); moving to another row, leaving the list, typing or closing the palette removes it. Other rows show no preview.
- [ ] Templates area: the text above the editor explains what a template is and how it is used; the field syntax is listed below the editor. The filter window explains what a filter is, how its steps run, and how to apply it.

## 6b. Modules, export and secret exceptions (Settings area)

- [ ] Settings → Snippets, Notizen, Pasteboards and Vorlagen each have the module switch at the top, all on by default.
- [ ] Switching a module off removes its sidebar item at once (and the window leaves its area for Zwischenablage); the Darstellung menu, the menu bar menu ("Snippets öffnen", "Neue Notiz", "Alle Notizen anzeigen"), the palette (Tab skips Snippets or Templates; ⌃⌥S opens the clipboard palette instead when Snippets are off) and the "Kurzbefehle …" window (no "Snippet-Suche öffnen" / "Neue Notiz" row) follow. ⌃⌥K does nothing while Notizen is off, open sticky notes disappear and come back when it is switched on.
- [ ] While Pasteboards is off, the clipboard area has no Pasteboard filter and no Pasteboard menu (a chosen filter is dropped), and in the palette `@Name` and pasteboard shortcuts are ordinary search text; switching it on restores all of it and the pasteboards are unchanged.
- [ ] While Snippets is off, copying code does not add snippets; switching it on again keeps the earlier snippets and collection resumes.
- [ ] Switching every module off and relaunching keeps the choice; the stored data (snippets, notes, pasteboards, templates) is unchanged after switching them on again.
- [ ] "Export" offers Sicherung, JSON and CSV; each asks for a folder and writes a file (`clipknot-backup-….clipknot-backup`, `clipknot-export-….json`, a `clipknot-csv-…` folder with five CSV files) and shows it in Finder. The result line names the file, the entry count and how many secrets were not exported.
- [ ] A copied token that was parked, and a clipboard entry the detector flags, appear in none of the three exports; a text declared "not a secret" (Ausnahme) is exported and imported like any other entry.
- [ ] "Sicherung importieren" with a Sicherung from this app adds nothing the second time ("Nichts importiert …"); on a fresh database (sandbox with --fresh) it restores clipboard entries with their times and sources, images, starred and pinned marks, snippets with variants, notes (closed, listed in Notizen), pasteboards with shortcuts and templates. A JSON or CSV file is refused with "Das ist keine ClipKnot-Sicherung".
- [ ] Retention warning for a backup: with Aufbewahrung on "30 Tage" (sandbox), "Sicherung importieren" of a Sicherung holding clipboard copies older than 30 days asks "Trotz Aufbewahrung von 30 Tagen importieren?" and names their number. Pinned, starred and pasteboard entries and entries with a newer copy are not counted. "Abbrechen" (also <kbd>Esc</kbd>) says nothing was imported, adds nothing (clipboard, snippets, notes, templates, pasteboards) and the button works again; "Trotzdem importieren" imports everything. With "Für immer", or a Sicherung without old entries, nothing is asked.
- [ ] Settings → Zwischenablage → Secrets: typing a text into "Text, der kein Secret ist" and "Als Ausnahme hinzufügen" lists "Eigene Ausnahme (N Zeichen)" (never the text); copying exactly that text then stores a normal entry instead of parking it; "Ausnahme entfernen" parks it again on the next copy.

## 7. Import (section of the Settings area)

- [ ] The sidebar has no Import item; Einstellungen > Allgemein has the sections "Textdatei importieren" and "Importe". "Datei wählen …" opens the file picker; a binary file and a file over 200 MB are refused with a message.
- [ ] The preview shows counts, samples and the split mode; changing the mode updates it. The samples sit on a rounded card.
- [ ] A file in which a long block holds one secret shows the warning about the share of text that is dropped.
- [ ] Importing creates entries labelled "Import" before the live clipboard history; running it again adds nothing.
- [ ] The preview names the time distribution: with date headings in the file the entries sit on those days, without them every block is a session of its own.
- [ ] Cancelling mid-import keeps the entries imported so far.
- [ ] Retention warning: with Aufbewahrung on "30 Tage" (sandbox), "Importieren" of a file with date headings older than 30 days asks "Trotz Aufbewahrung von 30 Tagen importieren?" with the number of old entries, the deletion within about an hour and the way to keep them ("Für immer"). "Abbrechen" (also <kbd>Esc</kbd>) keeps file and preview and adds nothing; "Trotzdem importieren" imports, and the next maintenance pass deletes exactly that many. It asks again for the next such file, also when the period was confirmed before. With "Für immer", or a file without old entries, nothing is asked.
- [ ] Imported secrets are parked, and the result reports any that could not be parked.
- [ ] Leaving Einstellungen > Allgemein (another settings pane or sidebar item) forgets the chosen file; coming back shows the start again. "Schliessen" does the same. A running import is not stopped by switching panes or areas; its result stays on screen until "Schliessen".
- [ ] Under "Importe" each imported file is listed with its entry count and date. The trash button asks first, then deletes only the entries that came from that import; "Rückgängig" next to the result restores them. An empty list says there are no imported entries.

## 8. Bitwarden (real vault)

Needs the `bw` CLI and a test vault; never use your main vault.

- [ ] Without `bw`, Einstellungen > Zwischenablage > Bitwarden says it is not installed and parked secrets stay in the Keychain.
- [ ] Without `bw` but with Homebrew, "Bitwarden-CLI installieren …" is offered; cancelling the dialog installs nothing, confirming installs `bw` and the status updates without a restart, and the button disappears.
- [ ] Without `bw` and without Homebrew, no install button is offered; only the "not installed" status shows.
- [ ] A failing installation (e.g. offline) shows a short message without paths, and the button stays available.
- [ ] Logged out: the status says to run `bw login` in a terminal.
- [ ] "Entsperren und Secrets übertragen …" opens a sheet for the master password; a wrong one shows "Masterpasswort falsch" and the sheet field is empty afterwards.
- [ ] With the right password, parked secrets appear as secure notes in the vault and the count is reported.
- [ ] Running the transfer twice does not create duplicate notes.
- [ ] While the transfer runs the section shows a spinner and the buttons are disabled; the status refreshes when the app comes back to the front. "Sperren" locks the vault again; offline, the status says secrets stay in the Keychain.
- [ ] Quitting the app locks the vault.

## 8b. Sticky notes

- [ ] «Neue Notiz» in the menu bar menu and <kbd>⌃</kbd><kbd>⌥</kbd><kbd>K</kbd> each open a note that floats above other apps' windows, also over a full-screen app, and takes the keyboard at once. "Alle Notizen anzeigen" opens the Notizen area.
- [ ] A note moves by dragging its background and resizes at its edges, down to a minimum size.
- [ ] Bold, italic, the bullet list and the checklist buttons work on a selection; Return continues a list item and ends the list on an empty item; clicking the box of a checklist line ticks and unticks it.
- [ ] The table button inserts a block whose columns line up with Tab; typing in it works.
- [ ] The colour menu offers five colours and the note changes colour at once.
- [ ] Quit and relaunch: every open note comes back with its text (formatting, ticks, table), position, size and colour.
- [ ] Move a note to a second display, unplug it and relaunch: the note appears on the main screen.
- [ ] The close button hides a note; after a relaunch it stays hidden. «Alle Notizen anzeigen» opens the main window on Notizen (⌘3 does too), where the hidden note is listed with its first line and age.
- [ ] In the notes area, selecting a hidden note shows it on its coloured paper with the same toolbar (bold, italic, list, checklist, table, colour, trash); edits are saved after a moment, also when switching to another note, closing the window or quitting.
- [ ] The notes table has the columns Notiz (with the length, "12 Zeichen", as the line under the title), Fenster ("Offen" while the note is a floating window), Geändert and Angelegt, and every header sorts it (last changed first at the start; a click on Fenster puts the open windows first; equal values stay last-changed first). The sort and the column widths are still there after a relaunch. The window button, the context menu, the Delete key and the search keep working after sorting, and the selected note stays selected. Choosing another colour in the editor changes the colour dot of that note in the table at once. The coloured paper of the selected note stays inside the detail area: the sidebar is not tinted (only the sidebar's own glass edge may pick up a faint glow), and the Fenster column shows "Offen" in full.
- [ ] A note that is open as a floating panel shows a window symbol in the list; selecting it says "Als Fenster geöffnet" with a button that brings the panel to the front. After closing the panel, the note becomes editable in the area.
- [ ] The plus button in the area adds an empty note (it does not open a panel); the trash button deletes it without asking while it is empty.
- [ ] The trash button asks before deleting a note with text and deletes an empty one without asking; the note does not return after a relaunch.
- [ ] <kbd>⌫</kbd> with a note selected in the list does what the trash button does: an empty note goes at once, a note with text asks "Notiz löschen?" (also for text typed a moment ago). Holding the key deletes at most one note. Nothing happens without a selection, for a note open as a floating window, or while the search hides the selected note. With the cursor in the note text or the search field, <kbd>⌫</kbd> deletes characters only; in an empty note it does not delete the note.
- [ ] Double click on a note in the list copies its plain text (no formatting), including text typed a moment ago, both for the note edited below the list and for a note open as a floating window. It copies the clicked note, also when another one was selected, creates no clipboard history entry, and leaves the clipboard unchanged for an empty note.
- [ ] A note that cannot be saved says so: paste more than 5 MB of text into a note. A red message says it is too large and is not saved. Select another note, add a new one, switch the area and come back: the text and the message are still there. "Als schwebende Notiz lösen" is refused with a message. Shorten the text: after a moment the message goes away and the text is saved.
- [ ] Do the same in a note window and close it (close button or <kbd>⌘</kbd><kbd>W</kbd>): it asks "Ungespeicherten Text verwerfen?". "Abbrechen" (default) keeps the window and its text; "Verwerfen" closes it, and the note holds what was saved last.
- [ ] Copying text out of a note creates a normal clipboard history entry; creating, editing and closing a note never creates one.
- [ ] Notes do not show up in the palette, the clipboard area, the export or after the maintenance pass; the database file stays unreadable as plain text.

## 9. Upkeep and quit

- [ ] Einstellungen > Zwischenablage > Aufbewahrung offers "Für immer" (default), "30 Tage", "90 Tage" and "365 Tage". Choosing a period when entries older than that exist (not pinned or starred) shows a dialog with their number; "Abbrechen" keeps "Für immer", "Bereinigen" saves the period. Choosing the same period again later asks nothing; choosing a period when nothing would be deleted asks nothing. The choice survives a restart.
- [ ] After the next maintenance pass (about a minute after launch) the old entries are gone from the palette and clipboard area; pinned and starred entries, snippets and entries in the bin remain. "Für immer" deletes nothing.
- [ ] After a few minutes of use, sessions and topics are rebuilt without visible lag.
- [ ] Quitting and relaunching keeps the clipboard history; the database file is not readable as plain text.
- [ ] "ClipKnot beenden" quits cleanly; no stray `bw` process remains.
- [ ] With nothing unsaved, quitting asks nothing. A comment still in its field or note text typed a moment ago is saved without a question.
- [ ] With a refused comment, an unsaved template and a note that is too large, quitting asks once "Ungespeicherte Änderungen verwerfen?" and names the number of each. "Abbrechen" (default, <kbd>Return</kbd>) keeps ClipKnot running with all drafts; "Verwerfen und beenden" quits. Also try quitting from the Dock icon menu and logging out: "Abbrechen" stops the logout.

## 10. Pasteboards

- [ ] The Pasteboards area opens from the sidebar (⌘4). The plus button asks for a name and creates the pasteboard; an empty name or an existing name (any case) is refused with a message in the sheet.
- [ ] In the clipboard area, "Pasteboard" on an entry adds it (checkmark) and a second click removes it; "Neues Pasteboard …" there creates one and adds the entry.
- [ ] The pencil button renames the selected pasteboard, the trash button asks "Pasteboard … löschen?" and deletes it only after "Löschen"; after deleting, its entries are still in the clipboard history. The list shows each pasteboard with its entry count, the entries show their first line and their shortcut.
- [ ] An entry's context menu (right click) "Kürzel festlegen …" sets a shortcut; the same shortcut on another entry is refused and names the pasteboard; "Kürzel entfernen" frees it; "Aus Pasteboard entfernen (bleibt in der Zwischenablage)" takes the entry out of the pasteboard.
- [ ] Every entry row ends with a trash button whose tooltip says "Aus Pasteboard entfernen (bleibt in der Zwischenablage)". It removes that row's entry without a confirmation, also when another row is selected; the entry count drops and the entry is still in the clipboard area.
- [ ] Make the main window as narrow as it gets, with the sidebar at its default width: the entry table shows all its columns without sideways scrolling, the trash button is fully visible, "Hinzugefügt" shows the whole day with the time below it, and a cut entity or shortcut is shown in full in its tooltip.
- [ ] Click an entry row and press <kbd>⌫</kbd>: that entry leaves the pasteboard and stays in the clipboard area. With no entry selected, or while typing in the search field, <kbd>⌫</kbd> removes no entry.
- [ ] Typing the shortcut in the palette shows that entry first; Return pastes it. "@Name" and "@Name text" limit the palette to that pasteboard.
- [ ] Pinned entries are at the top of palette search results and in "Vorschläge", not moved up in the unsearched clipboard history, and say "angeheftet".
- [ ] The toolbar filter in the clipboard area shows only the entries of the chosen pasteboard, also while searching.

## 10b. Pasting images

- [ ] Copy a screenshot (<kbd>⌘</kbd><kbd>⌃</kbd><kbd>⇧</kbd><kbd>4</kbd>), open the palette over an editor that accepts images and press <kbd>Return</kbd> on the "Bild" entry: the image is pasted, not the label text. Without the Accessibility permission the image is only copied and the palette says so.
- [ ] The paste adds no new clipboard history entry and does not raise the copy count of the image.
- [ ] With "Vorherige Zwischenablage wiederherstellen" on: copy some text, paste an image from the palette, and the text is back on the clipboard. Then copy an image, paste a text entry from the palette, and the image is back.
- [ ] <kbd>⌥</kbd><kbd>Return</kbd> on an image says "Filter gelten nicht für Bilder.", <kbd>⌘</kbd><kbd>Return</kbd> says "Bilder lassen sich nicht in die Warteschlange legen."; nothing is pasted or queued.
- [ ] In the clipboard area, select an image entry and click the copy button, then paste into an image-capable app: the image appears, not its label.
- [ ] A TIFF source (for example an image copied from Preview) pastes as an image as well.

## 10c. Text in images

- [ ] Take a screenshot of a page with a distinctive word and search for that word in the palette within a few seconds: the "Bild" entry is found and its subtitle says "Text aus Bild".
- [ ] In the clipboard area the detail of that entry shows "Text aus Bild:" and the recognised text below the label.
- [ ] Screenshot a page that shows an API key or password: the entry stays, but a search for words on it finds nothing, and the detail says the text was not stored.
- [ ] Einstellungen > Zwischenablage > «Text in Bildern erkennen» off: the earlier hits for words inside images are gone, the entries are still found by their label. On again: after a short while they are found by their text again.
- [ ] After upgrading with images already in the clipboard history, they become searchable by text within a few minutes, and the app stays responsive meanwhile.

## 10c2. Previews of colours and images

- [ ] Copy a colour (for example `#ff8800` or `rgb(255, 136, 0)`) and open the palette: the row shows a swatch instead of the type icon, and the subtitle ends in `#FF8800`. The clipboard area's list shows the same.
- [ ] Copy a screenshot: the palette and the clipboard area's list show a thumbnail, and the subtitle gains the pixel size (for example "1440 × 900 px") a moment later. The palette opens without delay even with many images in the clipboard history.
- [ ] Select a colour in the clipboard area: a large swatch sits above the text. Select an image: the picture is shown large above the label, and the info below starts with "Grösse: … px". Select a text entry: the preview area is gone.
- [ ] Switch between light and dark appearance: the swatch and the border follow.

## 10d. Formatting

- [ ] Copy a bold, coloured paragraph from a web page, open the palette over a word processor (Pages, TextEdit in rich mode) and press <kbd>Return</kbd> on that entry: the paste keeps the formatting.
- [ ] The same entry pasted into a terminal or a plain text field is plain text.
- [ ] <kbd>⌥</kbd><kbd>Return</kbd> › «Plain Text» pastes the same entry without formatting in the word processor.
- [ ] The clipboard history detail of that entry says «Enthält Formatierung (RTF, HTML)»; the copy button there also keeps the formatting.
- [ ] Copy a page that contains a secret in a hidden or tiny element: the entry is stored as text, with no formatting line in the detail.
- [ ] Copy the same text from a plain editor afterwards: the entry loses its formatting.

## 10e. System colours

- [ ] Open the main window next to System Settings, first in light and then in dark appearance, each also with "Increase contrast" on: the search field, the cards (clipboard detail, import, snippet editor), the pasteboard shortcut chips, the text editors and their borders look like the matching controls in System Settings, with no grey that is visibly lighter, darker or more transparent.
- [ ] Click into a text editor: the focus ring is the system focus ring. Open the topic picker and move the highlight: the selected row is a neutral grey and its text stays readable.

## 11. Upgrade from Clipkeep

Needs a Mac that still has Clipkeep 0.2.0 installed, or can install it. Never launch a ClipKnot build that does not contain the migration (any build before the migration commit on the rename branch) against real data: it would create an empty `ClipKnot/` folder and a new key, and the migration would then treat the upgrade as already done. The old data is never changed, so a run can be repeated after removing `~/Library/Application Support/ClipKnot/` and the ClipKnot Keychain items.

- [ ] Install Clipkeep 0.2.0 and create clipboard history entries, a snippet, a parked secret (copy a token) and an import of a small text file. Turn off "Safari-Kontext lesen (private Fenster nicht erkennbar)" and "Beim Anmelden starten". Quit Clipkeep.
- [ ] Start ClipKnot. Clipboard history, snippets and the parked secret are all there; the old `Clipkeep/` folder is unchanged. Safari reading is still off, and the Importe section of the Settings area lists the file imported in Clipkeep.
- [ ] Write down which system prompts appeared (Keychain password, Accessibility, Automation, notifications, launch at login), how many Keychain password prompts appeared, and that none appears on the second launch.
- [ ] Before the first Keychain password prompt a dialog explains why macOS asks. It appears once: after a restart, or on a Mac without Clipkeep data (fresh install), it does not appear.
- [ ] Declined database key prompt: remove `~/Library/Application Support/ClipKnot/` and the ClipKnot Keychain items, start ClipKnot and decline (or cancel) the prompt for the database key. The menu says "Aufzeichnung inaktiv: Zugriff erlauben und ClipKnot neu starten". After a restart and allowing the prompt, the clipboard history opens.
- [ ] Declined prompt: remove `~/Library/Application Support/ClipKnot/` and the ClipKnot Keychain items, start ClipKnot, allow the Keychain prompt for the database key and decline the one for `li.wuermli.clipkeep.parked-secrets.v2`. The parked secret stays listed as pending, not lost. Copy another secret: no second Keychain prompt appears and a notification says the secret was not parked. Quit and start again, allow the prompt: the parked secret can be revealed.
- [ ] Remove `~/Library/Application Support/ClipKnot/` and the ClipKnot Keychain items, start Clipkeep, then start ClipKnot while Clipkeep still runs. The menu asks to quit Clipkeep first and nothing is copied. After quitting Clipkeep, restarting ClipKnot migrates.
- [ ] Key mismatch: remove `~/Library/Application Support/ClipKnot/`, add a generic password in Keychain Access with service `li.wuermli.clipknot`, account `database-key` and any password, then start ClipKnot. The menu shows the one-line "Aufzeichnung inaktiv: Schlüssel passt nicht – Details …"; clicking it opens a dialog that says the old database cannot be opened with the stored key and names the Keychain item to delete. Delete that Keychain item (not the folder) and restart ClipKnot: the clipboard history opens.
- [ ] Key missing: on a Mac or test user without the old Keychain key, the menu shows "Aufzeichnung inaktiv: Schlüssel fehlt – Details …", clicking it opens the dialog about the missing key, and nothing is copied or installed.
- [ ] With a key message in the menu, trigger a settings save error: the line changes to the save error and is no longer clickable. Opening the menu again restores the key message as a clickable line.
- [ ] Both key messages fit on one menu line (about 60 characters) and the menu does not become wide; the dialog shows the full text.
- [ ] Only if Bitwarden is in use: notes that Clipkeep created are still found, and a second transfer does not duplicate them.
