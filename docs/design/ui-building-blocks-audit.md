# UI building blocks audit

## Purpose

This audit lists which UI elements of the main window are built once and reused, and which are
still assembled separately in each area. For every element it gives the status, the places in the
code, a recommendation and the ticket that covers it. The result is an implementation order and a
list of gaps that need new tickets.

The visual rules themselves (fonts by role, cards, colour, spacing) are in
[`app-ui.md`](app-ui.md) and are not repeated here.

## Method and scope

- Scope: the SwiftUI sources of the main window in `Sources/ClipKnotUI/`. The AppKit side
  (`Sources/ClipKnot/`: palette, status item, main menu, floating note window host) is covered in
  its own rows because it cannot use SwiftUI building blocks.
- Every count below comes from `grep` over `Sources/ClipKnotUI/` on the state of `main` this audit
  was written against. Counts are line matches, not unique views, and will drift.
- Status values:
  - **central**: one definition, used by all areas that need it.
  - **partly**: a central definition exists, but some places still build the element by hand.
  - **scattered**: no central definition; each area builds its own.
- "Ticket" names an existing ticket that covers or already delivered the element, or a proposal
  from the last section (`P1` to `P8`). Tickets numbered 137 to 149 are open work at the time of
  writing and are referenced by their subject.

## Toolbar

| Element | Status | Where | Recommendation | Ticket |
|---|---|---|---|---|
| Search field in the toolbar | central | `ToolbarSearchField` in `ToolbarSearchField.swift`; used in `ClipboardAreaView.swift` and `SnippetsAreaView.swift`. Notes, Pasteboards and Templates have none. | Reuse for the remaining list areas. | 146 |
| Search field in the filter editor | scattered | `FilterEditorView.swift` uses the system `.searchable` in the sidebar placement instead. | Switch to `ToolbarSearchField` together with the other areas, so the field looks the same everywhere. | 146, P6 |
| Toolbar content per area | scattered | One `.toolbar { ... }` per area view: `ClipboardAreaView`, `SnippetsAreaView`, `TemplatesAreaView`, `NotesAreaView`, `PasteboardsAreaView`, `FilterEditorView` (6 areas), each with its own `ToolbarItemGroup`. | Keep the per-area content (the items differ), but fix a shared order (help, filters, add/delete actions, search) and give the group a helper so the order cannot drift. | P1 |
| Filter pickers in the toolbar | scattered | `ClipboardAreaView.swift` (4 pickers: view mode, entity, topic, pasteboard) and `SnippetsAreaView.swift` (language, topic). Widths are set per picker (`frame(maxWidth: 140)`, `130`). The "All x" first entry and the `"label (count)"` text are rebuilt each time. | Add a `FilterPicker` that takes the "all" title, the choices and a count, and owns the width. | P2 |
| Add / delete toolbar buttons | scattered | `Button("...", systemImage: "plus")` in `SnippetsAreaView`, `TemplatesAreaView`, `NotesAreaView`, `PasteboardsAreaView`, `FilterEditorView`; the delete button (`systemImage: "trash"`) in `TemplatesAreaView` and `PasteboardsAreaView`. | Add `AddToolbarButton` and `DeleteToolbarButton` (title, system image, disabled state). | P2 |
| Help button in the toolbar | central | `HelpButton.swift`, texts in `HelpTexts.swift`; used in the toolbars of Snippets, Templates, Notes, Pasteboards, Filters and Import (6 call sites). | Done. Clipboard has no help button; decide whether it needs one. | 131 |
| Placeholder toolbar item | central | `MainWindowView.swift` (`placeholderToolbarItem`), one place. | None. | none |

## Input fields

| Element | Status | Where | Recommendation | Ticket |
|---|---|---|---|---|
| Single-line text field | central | `InputField` in `InputField.swift`; 15 call sites in `TemplatesAreaView`, `SnippetsAreaView`, `TemplateFillView`, `BitwardenSettingsSection` (secure), `SnippetCreateSheet`, `ToolbarSearchField` (search), `FilterEditorView`, `TextInputSheet`, `SettingsPrivacySections`. The only direct `TextField(` / `SecureField(` calls are inside `InputField.swift`. | None. | 126 |
| Multi-line text area | central | `InputTextArea` in `InputField.swift`; used in `TemplatesAreaView`, `SnippetsAreaView`, `SnippetCreateSheet`, `FilterEditorView`. The only direct `TextEditor(` call is inside `InputField.swift`. | None. | 126 |
| Apple-style text input in the template editor and the snippet comment | central, look pending | The template editor and the snippet comment already use `InputField` / `InputTextArea`, so the new look is a change to `InputField.swift` only. | Change the central style, not the call sites. | 147 |
| Picker in forms | scattered | 21 `Picker(` lines: toolbars (see above), `SettingsAreaView.swift` (4), `SettingsCaptureSections.swift` (4), `ImportAreaView.swift`, `SnippetCreateSheet.swift`, `TopicChoiceSheet.swift`, `TemplateFillView.swift`, `FilterEditorView.swift`, `SnippetsAreaView.swift` (variant). Style (`.menu`, `.segmented`, default) is chosen per picker. | Settings pickers sit in a `Form` and follow system style; leave them. Only the toolbar and sheet pickers need a decision on style. | P2 |
| Palette search field (AppKit) | scattered | `Sources/ClipKnot/PaletteController.swift` builds an `NSTextField` by hand (also `NoticeHUD.swift` and `ShortcutsWindowController.swift` for labels). | Cannot share `InputField`. Restyle in step with the SwiftUI field. | 139 |

## Buttons

| Element | Status | Where | Recommendation | Ticket |
|---|---|---|---|---|
| Menu item buttons (context menu) | central | `EntryMenuButton` and `EntryDeleteMenuButton` in `EntryMenuButtons.swift`; used in `SnippetsAreaView`, `NotesAreaView`, `PasteboardsAreaView`, `TemplatesAreaView`, `FilterEditorView`. | Extend to the Clipboard menus (see Menus). | 130 |
| Cancel / confirm button row of a sheet | scattered | `TextInputSheet.swift`, `SnippetCreateSheet.swift`, `TopicChoiceSheet.swift`, `BitwardenSettingsSection.swift`; each builds `Button("Abbrechen", role: .cancel)` plus a default action, and only `SnippetCreateSheet` marks the confirm button `.borderedProminent`. | Add a `SheetActions` view. | P3 |
| Editor footer buttons | scattered | `TemplatesAreaView.swift` (save, `.borderedProminent`), `FilterEditorView.swift` (copy, delete, save), `SnippetsAreaView.swift` (cancel, save, edit, delete, copy). | Same role as the sheet row; cover with one footer view. | P3 |
| Destructive confirmation dialog | scattered | 12 `.confirmationDialog` lines. Delete confirmations in `TemplatesAreaView`, `SnippetsAreaView`, `NotesAreaView`, `NoteView`, `PasteboardsAreaView`, `FilterEditorView`, `ImportAreaView` each repeat `Button("Löschen", role: .destructive)` and `Button("Abbrechen", role: .cancel)`. | Add a `confirmDeletion(...)` view modifier taking title, message and action. | P4 |
| Per-row action buttons | scattered | No central definition. Row actions exist only as context menus (9 `.contextMenu` lines) and as small borderless icon buttons in `SettingsPrivacySections.swift`, `FilterEditorView.swift` (step rows) and `NoteView.swift` (`symbolButton`). | Build one `RowActionButton` when the ticket is done; reuse the 138 design for the step rows and settings lists. | 138, P5 |
| Borderless icon buttons | scattered | `buttonStyle(.borderless)` in `NoteView.swift`, `FilterEditorView.swift`, `SettingsPrivacySections.swift` (3 times); 11 `buttonStyle` lines in total. | Fold into `RowActionButton`. | P5 |
| Settings action buttons | partly | 133 `Button(` lines in total; most in `Form` sections of `Settings*`, `BitwardenSettingsSection`, `DataTransferSections`, which use the system default style on purpose. | Leave as is. | none |
| Icon button in the floating note | scattered | `NoteView.swift` `symbolButton` (format bar). | Keep local; it belongs to the floating note, not the main window. | none |

## Rows

| Element | Status | Where | Recommendation | Ticket |
|---|---|---|---|---|
| Row layout (icon column + text) | partly | `EntryRowLayout` and `EntryRowMetrics` in `EntryRowLayout.swift`: used in `EntryPreviewView.swift` (Clipboard), `PasteboardsAreaView.swift` (2). Notes (`NotesAreaView.swift`), Filters (`FilterEditorView.swift`) and Templates (`TemplatesAreaView.swift`) build their own `HStack` or plain `Text`; Snippets uses a `Table` (`SnippetsAreaView.swift`). | Move Notes, Templates and Filters onto `EntryRowLayout`; decide whether the Snippets table stays a table. | 135, 137 |
| Central list column for notes, pasteboards and templates | scattered | Each of the three areas has its own `List` with its own selection binding (`NotesAreaView`, `PasteboardsAreaView`, `TemplatesAreaView`). | One shared list column view. | 137 |
| Shared table for lists | central | `AreaTable` (`AreaTable.swift`) wraps `Table` with a style (`AreaTableStyle`: `.roomy` for the lists of the areas, `.compact` for dense tables), selection, a sortable header, a row context menu, a double click, the Delete key, an empty state and a minimum height. The first column is an `AreaPrimaryCell` (leading symbol, tile or dot, title, optional secondary line); further columns use the cells and widths of `AreaTableCells.swift` (`AreaTextCell`, `AreaDateCell`, `AreaCountCell`, `AreaStatusCell`, `AreaSymbolCell`, `AreaRowActionsCell`, `AreaColumnWidth`). The sort order and the column widths, order and visibility are remembered per area by `AreaTableStore`. Snippets, Notes, Pasteboards and Templates use it; the Clipboard stays a grouped `List` (day headers) whose rows take their metrics from the same style (`EntryRowMetrics`). | Keep new lists on `AreaTable` with `.roomy`. A table has a pinned column header, which makes the system draw the toolbar above it slightly lighter than the content; that is the same in every area that uses it. | 160, 162, 163, 164 |
| Date and time in a list | central | `AreaDateFormat` (`AreaDateFormat.swift`) writes every date: relative ("vor 9 Sek."), absolute (day and time in one line) or day and time as two parts. `AreaDateCell` shows the third as the day on the first line and the time below it in the secondary style, so a narrow column does not cut a single string in the middle; the other areas use this style where a list shows when something was copied or changed. Snippets keep their relative and absolute columns. | Use `AreaDateCell` in the other areas when they move onto `AreaTable`. | 160 |
| Area frame: list, divider, detail | central | `AreaListDetail` in `AreaListDetail.swift`, built on `ResizableSplit` and `SplitLayout`; used by Clipboard, Snippets, Notes, Pasteboards and Templates (list on top, detail below, draggable horizontal divider). The clipboard detail splits its text and info with a second `ResizableSplit`; the filter editor runs in its own window with a `NavigationSplitView` (`FilterEditorView.swift`). | The filter editor stays a split view of its own window. | P6 |
| Row type icon and tile | central | `AreaTone.color(for:)` in `AreaStyle.swift`, `AreaIconTile.swift` (sidebar tiles). | None. | 129, 142 |
| Empty state | partly | `AreaPlaceholderView` for the module placeholder, plus empty-list messages written in each area. | Check that every area's empty text uses `AreaFont.note`. | P7 |

## Cards and sizes

| Element | Status | Where | Recommendation | Ticket |
|---|---|---|---|---|
| Card background | central | `View.areaCard(_:)` and `AreaShape.cornerRadius` in `AreaStyle.swift`; used in `InputField.swift`, `SnippetsAreaView.swift`, `DetailInfoView.swift`, `ClipboardDetailView.swift`, `ImportAreaView.swift` (5 call sites). | None. | none |
| Other corner radii | scattered | `EntryPreviewView.swift` uses `RoundedRectangle(cornerRadius: 4)` for swatches; `AreaIconTile.swift` has its own radius; AppKit side has `Metrics.Radius` in `Sources/ClipKnot/Theme.swift` (12 and 10). | Name the swatch radius in `AreaShape`; keep the tile and the AppKit radii separate and documented. | P7 |
| Detail info block | central | `DetailInfo.swift`, `DetailInfoView.swift`. | Used only by the Clipboard detail; reuse for notes and templates once those have metadata. | 136, 143 |
| Spacing | partly | `AreaSpacing` in `AreaStyle.swift` is used by `DetailInfoView`, `DetailInfo` and `ClipboardDetailView`. 29 `.padding(` lines remain; 9 of them are fixed numbers (`16`, `20`, `12`, `8`) in sheets and editors (`TemplatesAreaView`, `FilterEditorView`, `TextInputSheet`, `SnippetCreateSheet`, `TopicChoiceSheet`, `BitwardenSettingsSection`, `HelpButton`, `SnippetsAreaView`). | Move the editor padding (16) and the sheet padding (20) into `AreaSpacing`. | P3, P7 |
| Sheet width | scattered | `.frame(width:)` of 360 (`TextInputSheet`, `BitwardenSettingsSection`), 420 (`TopicChoiceSheet`), 520 (`SnippetCreateSheet`). | Name the widths (compact, regular, wide) in one place. | P3 |
| Snippet detail resize | scattered | The snippet detail editor has fixed heights (`frame(height: 140)` and `minHeight: 140, maxHeight: 140` in `SnippetsAreaView.swift`). | Part of the ticket; build it with `InputTextArea`. | 148 |
| Inner container border | scattered | No shared container; each area view builds its own detail container. | Put the border on `AreaListDetail`. | 140 |

## Help

| Element | Status | Where | Recommendation | Ticket |
|---|---|---|---|---|
| Help popover and texts | central | `HelpButton.swift`, `HelpTexts.swift`; 6 call sites (see Toolbar). | None. | 131 |
| Tooltips (`.help`) | scattered | 20 `.help(` lines. 4 are on toolbar buttons and pickers (`SnippetsAreaView`, `NotesAreaView`, `ClipboardAreaView`), the rest in `SettingsAreaView`, `SettingsPrivacySections`, `NoteView`, `EntryPreviewView`, `ImportAreaView`. Most tooltip strings are literals in the view; only `HelpTexts.scriptInterface` is shared. | Tooltips are short and tied to one control; keeping them local is fine. Move only the ones repeated in more than one place into `HelpTexts`. | P7 |
| Explanatory text blocks | partly | `Text(HelpTexts.templates)`, `Text(HelpTexts.filters)` in `TemplatesAreaView` and `FilterEditorView` use the shared string; other hints are literals using `AreaFont.note` / `AreaFont.detail`. | None. | 131 |

## Menus

| Element | Status | Where | Recommendation | Ticket |
|---|---|---|---|---|
| Context menu items | partly | 9 `.contextMenu` lines. Using `EntryMenuButton`: Snippets, Notes, Pasteboards, Templates, Filters. `ClipboardEntryActions.swift` builds its own `Button(...)` items (11 buttons) for the Clipboard rows, including the topic and session menu. | Build the Clipboard items with `EntryMenuButton`. | 130, P8 |
| Menus inside the floating note | scattered | `NoteView.swift` uses `Menu` with `.menuStyle(.borderlessButton)` twice (table, colour). | Keep local. | none |
| Palette menu items (AppKit) | scattered | `PaletteController.swift` builds an `NSMenu` by hand ("Einfügen mit Filter ..."). | Add the new items there, no shared type possible. | 144, 145 |
| Main menu and status item (AppKit) | central | `MainMenuController.swift`, `StatusItemController.swift`, one definition each. | None. | none |
| Navigation history back / forward | not built | No toolbar or menu support. | Adds a toolbar pair; place it in the shared toolbar helper. | 141, P1 |

## Colours

| Element | Status | Where | Recommendation | Ticket |
|---|---|---|---|---|
| Semantic state colours | central | `AreaTone` (success, failure, warning, info, pinned, secret), `ToneLabel`, `SyntaxStatusView` in `AreaStyle.swift`. | None. | 129 |
| Entry type colours | central | `AreaTone.color(for:)`, used by `EntryPreviewView.swift` and `PasteboardsAreaView.swift`. | None. | 129 |
| Sidebar tile colours | central | `AreaTileColor` in `AppArea.swift`, applied in `AreaIconTile.swift`. | None. | 142 |
| Foreground styles | partly | 46 `foregroundStyle(` lines. The bulk use `.secondary` / `.tertiary`, which is the system's semantic style and acceptable. Non-semantic uses: `.black` and `NSColor.black` in `NoteView.swift` and `NoteTextEditing.swift` (text on note paper), `.white` in `AreaIconTile.swift`. | Acceptable where the background is fixed. | none |
| Note paper colours | central | `NoteColor.paperColor` in `NoteEditorModel.swift`; used by `NoteView.swift` and `NotesAreaView.swift`. | None. | none |
| Syntax highlight colours | central | `SnippetHighlightedText.swift` (one place, adapts to appearance). | None. | none |
| Fonts | partly | `AreaFont` has 49 uses across 21 files. Raw `.font(` with a literal size: `AreaIconTile.swift` (12 pt medium). AppKit has `Theme.swift` fonts. | Add a role for the sidebar glyph size. | P7 |
| Appearance settings (AppKit) | central | `Theme.swift` and `Metrics` in `Sources/ClipKnot/`, used by the palette and the note panel. | The SwiftUI side does not read `Theme`; accept the split. | none |

## Recommended implementation order

1. **Tickets in flight first** (they change shared files, so their results should land before
   new blocks are built): 137 (central list column), 143 (detail info structure), 139, 144, 145
   (palette), 147 (input look), 142 (sidebar icons, already merged).
2. **P3 sheet and editor actions** and **P4 deletion confirmation**: small, mechanical, 7 and 4
   call sites, no look change.
3. **P2 toolbar pickers and add/delete buttons**: removes the largest duplicated block (6
   pickers in two toolbars plus 5 add buttons). Do it before 146 so the new search fields land in
   the shared toolbar.
4. **P1 shared toolbar order**, then 146 (search in notes, pasteboards, templates) and 141
   (navigation history).
5. **138 and P5** (row actions) once 137 has fixed the list column.
6. **P6 area frame decision for Snippets and Filters**, then 140 (inner border) and 148 (resize), because
   both are easiest on a single frame.
7. **P8 Clipboard menus** and **P7 clean-up** (radius, spacing constants, font role, tooltips).

## Gaps proposed as new tickets

No ticket has been created for any of these.

| Id | Title | Why | Rows covered |
|---|---|---|---|
| P1 | Shared toolbar helper and order | Six areas build `ToolbarItemGroup` by hand; navigation (141) and search (146) will touch all of them. | Toolbar content per area |
| P2 | `FilterPicker` and add/delete toolbar buttons | 6 toolbar pickers and 5 add / 2 delete buttons repeat the same shape. | Filter pickers, add / delete buttons, picker style |
| P3 | Sheet and editor action rows, sheet widths and padding | 4 sheets and 3 editors repeat the cancel / confirm row; widths 360 / 420 / 520 and padding 16 / 20 are literals. | Cancel / confirm row, editor footer, sheet width, spacing |
| P4 | `confirmDeletion` modifier | 12 `.confirmationDialog` lines repeat the same two buttons. | Destructive confirmation dialog |
| P5 | `RowActionButton` for borderless icon buttons | Same borderless icon button is built 4 times outside of 138's list rows. | Per-row action buttons, borderless icon buttons |
| P6 | Filter editor layout against `AreaListDetail`; filter search to `ToolbarSearchField` | The filter editor does not use the shared frame or the shared search field. | Area frame, search field in the filter editor |
| P7 | Constants clean-up: swatch radius, editor and sheet padding, sidebar glyph font role, empty-state text, repeated tooltips | Small leftovers of 129, 135 and 136. | Other radii, spacing, fonts, tooltips, empty state |
| P8 | Clipboard and sidebar context menus on `EntryMenuButton` | The only context menus that still build plain `Button`s. | Context menu items |
