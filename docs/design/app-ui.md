# App UI design

How the ClipKnot main window is structured, and the rules every area follows. It is the basis for the child issues of CLIPK-97 (main window, areas, settings, dropdown).

Statements marked **(HIG)** come from the Apple Human Interface Guidelines pages listed under [Sources](#sources). Statements marked **(author)** are decisions of this project, not requirements of a guideline.

## References and what is taken from them

| Reference | What it shows | Taken over | Not taken over |
|---|---|---|---|
| Apple Mail | Sidebar, list and reading pane in one window; settings in a separate window with a left list of panes | Sidebar → list → detail structure for clipboard history, snippets and notes; a left-hand list of panes inside settings | Settings as a separate window (ClipKnot keeps them in the main window, by product decision) |
| Pearcleaner | One SwiftUI main window with a unified toolbar; page switching through an enum; tabbed settings window; the sidebar width is a stored setting | One main window, unified toolbar, remembered sidebar width | Switching pages with a toolbar menu and a custom window style: ClipKnot uses a standard navigation split view |
| Raycast | Settings opened with ⌘, as a window with tabs (General, Shortcuts, Keyboard, Advanced …); a per-setting search; menu-bar item with Settings and Quit | Settings opened with ⌘, as the standard entry; a menu-bar item that only offers the essentials | Per-setting search and the hotkey overview are new features and out of scope here |

Pearcleaner's settings internals were not read in detail; its settings structure is therefore a loose reference only.

## Window anatomy

- **One main window** **(HIG: "There can be only one main window per app")**. Closing it does not quit the app.
- **Navigation split view:** a sidebar with the top-level areas on the leading side, the area's content to its right. Areas with a collection (clipboard history, snippets, notes, pasteboards, templates) show a list and a detail pane, like Mail.
- **Sidebar:** one flat level of areas **(HIG: at most two levels)**. It can be hidden and shown with a toolbar button and a *Show Sidebar / Hide Sidebar* command in the View menu, and it is visible by default **(HIG)**. It does not carry critical actions at its bottom **(HIG)**.
- **Order of areas (author):** Zwischenablage, Snippets, Notizen, Pasteboards, Templates, Einstellungen. Einstellungen is the last item. The import and the export of all data are sections of Einstellungen > Allgemein; a switched-off module (Snippets, Notizen, Pasteboards, Templates) is not listed.
- **Title:** the window title shows the selected area's name, not the app name, and stays short **(HIG: not the app name, under about 15 characters)**.
- **Toolbar:** unified with the title. Leading: sidebar toggle. Trailing: search and at most one primary action per area. Keep to at most three groups, use system symbols without borders, and offer every toolbar item as a menu command too **(HIG)**. There is no settings button in the toolbar; settings are reached from the sidebar and from the App menu **(HIG)**.
- **Dividers:** the thin divider style **(HIG)**. The selection is highlighted persistently in every pane that leads to the detail pane **(HIG)**.
- **Sizes (author, starting values to tune in the shell issue):** default window 1000 × 680 pt, minimum 760 × 480 pt, sidebar 200 pt wide with a minimum of 160 and a maximum of 280. The HIG gives no values.
- **State:** the selected area, the selected settings pane, the window frame and the sidebar visibility are restored on the next launch **(author)**.

## Settings

- **Entry points:** the sidebar item *Einstellungen*, ⌘, and *Einstellungen …* in the App menu **(HIG: item in the App menu, standard shortcut)**. ⌘, selects the sidebar item in the main window; there is no second settings window **(author, product decision)**.
- **Decision (2 of 2) — layout:** the settings area is a two-level layout: a list of panes on the left of the area (180 pt wide, with the icon tiles of the main sidebar), the selected pane's grouped form on the right (the Mail pattern), not one long scrolling form. The sidebar itself stays one level. The last viewed pane is restored **(HIG: "Restore the most recently viewed pane")**. An entry that points at one section opens its pane: the clipboard access hint in the menu bar menu opens Allgemein.
- **Panes (author):** one for the app as a whole, one for the clipboard (always on) and one per module.

| Pane | Sections |
|---|---|
| Allgemein | Start (pause, launch at login); palette, shortcuts and filters; Darstellung; Systemberechtigungen; Skript-Schnittstelle (one switch, off by default, for the `clipknot` command-line tool); text import and imports; export and backup import |
| Zwischenablage | Einfügen; Erfassung; Aufbewahrung; Ignorieren; Secrets; Bitwarden |
| Snippets | module switch; automatic snippet capture and the backfill from the clipboard history |
| Notizen | module switch; Notizfarben |
| Pasteboards | module switch |
| Vorlagen | module switch |

- **Module panes (author):** a module pane stays listed while its module is off, because that is where it is switched on again; its other options are then disabled and keep their stored values.
- **Fewer settings is better** **(HIG)**: no setting is added in this epic; task-specific options stay where they are used.

## Window host and application menu

- **Decision (author):** the main window is an `NSWindow` that hosts the SwiftUI `MainWindowView` through `NSHostingController`, created the first time it is requested. The app keeps its AppKit entry point (`main.swift` with `AppDelegate`) and runs as a regular app. A SwiftUI `Window` scene was not used because on macOS 14 a scene window opens at launch, and there is no `defaultLaunchBehavior` to suppress it; the app must start quietly in the menu bar, also when it is started at login.
- The application menu bar (App, Edit, View, Window) is built in code by `MainMenuController`, because a SwiftUI `App` is not what drives the app. The Edit menu is required so text fields in the window support the standard editing commands.
- The frame is restored through the window's frame autosave name.

## Menu bar item

- **Decision (1 of 2):** the menu-bar item stays an `NSStatusItem`. It already shows the paused state and a menu; `MenuBarExtra` brings no benefit that justifies the migration.
- It shows a **menu**, not a popover, with the entries: Zwischenablage öffnen, Snippets öffnen, Neue Notiz, Alle Notizen anzeigen, Aufnahme pausieren / fortsetzen, Einstellungen, Beenden. An action available in the dropdown is also available as a command in the app's menus.
- The HIG guidance on menu bar extras was only available as an extracted summary (menu rather than popover, a symbol as icon, same functionality in a Dock menu); the Dock menu is not part of this epic.

## App menus

Standard order **(HIG)**: App, File, Edit, View, Window, Help.
- **App:** About ClipKnot, Einstellungen … (⌘,), Hide, Hide Others, Show All, Quit.
- **View:** Show / Hide Sidebar (the title reflects the state), one entry per listed area with ⌘1 to ⌘6, fewer when modules are off **(author)**.
- **Window:** the standard system items.
- Menu items are disabled instead of hidden when they do not apply **(HIG)**.

## Visual rules (author)

- **Type:** system fonts with the semantic text styles; monospaced only for copied content and code.
- **Fonts by role:** the areas take their text styles from `AreaFont` (`detail` for hints, counts and secondary lines, `note` for explanatory messages, `heading` for block and sheet titles, `code` and `codeLabel` for monospaced text) instead of choosing a style per view.
- **Cards:** editors, code views and notes are drawn with `.areaCard()`, one corner radius (`AreaShape.cornerRadius`, 8 pt) for every area. The Settings form sits on the same area background as the other areas.
- **Colour:** semantic system colours only, so light and dark appearance and the accent colour follow the system. The sidebar icons use the accent colour **(HIG default)**. No custom palette.
- **Icons:** SF Symbols throughout; one symbol per area, defined once in `AppArea.symbolName`.
- **Spacing:** multiples of 4 pt; content padding of 16 pt; consistent row heights per list.
- **Notes:** the note table sorts by every column (title, window state, last change, creation date); the length in characters is the line under the title; notes that tie come last changed first.
- **Pasteboards:** the pasteboard table sorts by name, entry count and creation date; its entries table has the columns of the clipboard table (content with size line, entity, copy date as "Hinzugefügt") plus the shortcut, built from the same cells. Its rows end with a button that removes the entry from the pasteboard, and the Delete key removes the selected one; neither asks, as the entry stays in the clipboard history. So that every column fits the minimum window width with the default sidebar, the entries table is tighter than the others: entity and shortcut are cut earlier (full text in the tooltip), the time of "Hinzugefügt" stands below the day, and the button column holds one button.
- **List rows:** every list is an `AreaTable` with `AreaTableStyle.roomy`: a row of about 52 pt with a secondary line and about 40 pt without, a 32 pt leading square, 12 pt between cells, a rounded selection, no zebra stripes. Use `.compact` only for a dense table that must show many rows at once. The first column is an `AreaPrimaryCell`; further columns carry the other attributes, each with an `AreaColumnWidth` whose minimum is its ideal width, so a narrowing window never cuts a title or a value of a fixed format: the first column gives way, down to its own minimum (200 pt for clipboard entries and snippets, 160 pt for notes, pasteboards, pasteboard entries and templates), and below that the table scrolls sideways. Every change of the table width goes to the first column (the one without a maximum width), also for a layout stored in a wider window; once it is at its minimum, the other columns give back what they have above theirs. Cells with text that may be cut (the first column, entity, shortcut and topic) have a tooltip with the full text, line breaks and indentation kept, cut after 20 lines or 1000 characters with "…"; values of a fixed format and day headings have none. A tooltip is built from what the list holds, so a secret shows its placeholder label only. The creation date ("Angelegt") is always the last column before the row buttons. The clipboard is an `AreaTable` too: a `Table` has no sections, so each day heading is a row of its own in front of its entries, the size and marks (pinned, starred, secret) are the line under the title, and the columns after the title are entity and copy date. Dates follow the region and clock settings of macOS and have no comma between day and time.
- **Empty states:** every list has a short message saying what the area is for.
- **Language:** all user-facing text is German.
- **Floating panels:** the quick palette and the note panel keep their floating behaviour; they use the same type, colour and spacing rules and no custom window chrome.

## Open points for later children

- How closely the palette and note panel follow the main window's look can be refined when the notes area is built.
- A search across settings and a list of all hotkeys are possible later features and not part of this epic.

## Sources

- Apple HIG: [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars), [Split views](https://developer.apple.com/design/human-interface-guidelines/split-views), [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [Windows](https://developer.apple.com/design/human-interface-guidelines/windows), [Settings](https://developer.apple.com/design/human-interface-guidelines/settings), [The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar), [Designing for macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos)
- Pearcleaner: [repository](https://github.com/alienator88/Pearcleaner), `PearcleanerApp.swift` and `Views/MainWindow.swift`
- Raycast: [manual](https://manual.raycast.com/) and [settings](https://manual.raycast.com/settings)
- Apple Mail: [user guide](https://support.apple.com/guide/mail/welcome/mac) and [settings](https://support.apple.com/guide/mail/change-settings-mlhl075989ef/mac)
