# Area table styles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give every list area one roomy, configurable table look: `AreaTable` takes a style, offers a shared primary cell (icon, title, optional secondary line) and keeps further columns.

**Architecture:** `AreaTableStyle` holds the metrics of a table (presets `.compact`, `.roomy`). `AreaPrimaryCell` is the shared first column. `AreaTable(area:style:…)` applies the style once. Snippets, notes, pasteboards and templates use `AreaTable`; the clipboard stays a grouped `List` and adopts the same metrics.

**Tech Stack:** Swift, SwiftUI `Table` (macOS), Swift Testing, `scripts/test.sh`, `scripts/lint.sh`, `scripts/sandbox.sh`.

**Spec:** `docs/superpowers/specs/2026-11-30-area-table-styles-design.md`

## Global Constraints

- User-facing text is German; code, comments, identifiers and commits are English.
- Commit subjects use `<type>: <description>`, imperative, at most 72 characters, no attribution trailers; branch off `main`, never commit to it.
- Tests use Swift Testing (`import Testing`, `@Test`), in `Tests/ClipKnotUITests/`.
- Run `./scripts/lint.sh --fix` before every commit that touches Swift.
- Row metrics (starting values, tune on screen): roomy row 38 pt, 52 pt with a secondary line, cell spacing 12 pt, leading tile 32 pt, selection radius 8 pt inset 8 pt from the pane edge, no zebra stripes. Compact row 28 pt.
- Spacing is a multiple of 4 pt where the design allows (`docs/design/app-ui.md`).
- Sort order and column widths stay remembered per area (`AreaTableStore` keys unchanged).
- The clipboard keeps its day headers.

## Review Focus

- A row with an empty subtitle string must lay out like one without a subtitle (no empty second line).
- A very long title or code snippet is truncated to one line, never wraps and never changes the row height.
- A stored sort or column setting from before this change still loads (the `AreaTableStore` format is untouched).
- An area with no rows shows its empty state, with and without an active search (`AreaEmptyState.searched`).
- Deleting through the Delete key and the context menu still acts on the clicked or selected row in every migrated area.

---

### Task 1: Table style metrics

**Files:**
- Create: `Sources/ClipKnotUI/AreaTableStyle.swift`
- Test: `Tests/ClipKnotUITests/AreaTableStyleTests.swift`

**Interfaces:**
- Produces: `struct AreaTableStyle: Equatable` with `rowHeight: CGFloat`, `rowHeightWithSubtitle: CGFloat`, `cellSpacing: CGFloat`, `leadingSide: CGFloat`, `alternatesRowBackgrounds: Bool`; `static let compact`, `static let roomy`; `func rowHeight(hasSubtitle: Bool) -> CGFloat`.

- [ ] **Step 1: Write the failing tests** in `AreaTableStyleTests`:
  - `roomyIsTallerThanCompact`: `AreaTableStyle.roomy.rowHeight > AreaTableStyle.compact.rowHeight`.
  - `aSubtitleMakesARowTaller`: for both presets `rowHeight(hasSubtitle: true) > rowHeight(hasSubtitle: false)`.
  - `roomyValuesMatchTheDesign`: roomy `rowHeight == 38`, `rowHeightWithSubtitle == 52`, `cellSpacing == 12`, `leadingSide == 32`, `alternatesRowBackgrounds == false`.
  - `compactRowIs28`: `AreaTableStyle.compact.rowHeight == 28`.
- [ ] **Step 2: Run** `./scripts/test.sh --filter AreaTableStyleTests`. Expected: FAIL (type not defined).
- [ ] **Step 3: Implement** `AreaTableStyle` as a plain value type in `AreaTableStyle.swift` with the two presets and `rowHeight(hasSubtitle:)`. Doc comment says which view picks which preset.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat: add table style metrics for the area tables`.

### Task 2: Shared primary cell

**Files:**
- Create: `Sources/ClipKnotUI/AreaPrimaryCell.swift`
- Test: `Tests/ClipKnotUITests/AreaPrimaryCellTests.swift`

**Interfaces:**
- Consumes: `AreaTableStyle` (Task 1), `AreaListLeading` and `AreaFont` (existing).
- Produces: `struct AreaPrimaryCell: View` with `init(leading: AreaListLeading = .none, title: String, subtitle: String? = nil, titleStyle: AreaTextCell.Style = .primary, style: AreaTableStyle = .roomy)`; `static func hasSubtitle(_ subtitle: String?) -> Bool` (false for nil and for an empty or whitespace-only string). Extend `AreaListLeading` with `case tile(String)` (a rounded square of `leadingSide` holding a short text such as a language code).

- [ ] **Step 1: Write the failing tests**: `hasSubtitle(nil) == false`, `hasSubtitle("") == false`, `hasSubtitle("  ") == false`, `hasSubtitle("git") == true`; `AreaListLeading.tile("SQL") != AreaListLeading.tile("YML")`.
- [ ] **Step 2: Run** `./scripts/test.sh --filter AreaPrimaryCellTests`. Expected: FAIL.
- [ ] **Step 3: Implement** `AreaPrimaryCell`: leading element in a `style.leadingSide` square (reuse the symbol and dot drawing of `AreaList.leading`; move it into a shared helper so `AreaList` and this cell do not duplicate it), then a `VStack(alignment: .leading, spacing: 2)` with the title (one line, truncating) and, when `hasSubtitle`, the subtitle in `AreaFont.detail`, `.secondary`, one line. Use `style.rowHeight(hasSubtitle:)` as the cell's minimum height.
- [ ] **Step 4: Run** the filter again. Expected: PASS.
- [ ] **Step 5: Commit** `feat: add the shared primary cell for the area tables`.

### Task 3: AreaTable takes a style (spike on snippets)

**Files:**
- Modify: `Sources/ClipKnotUI/AreaTable.swift`, `Sources/ClipKnotUI/SnippetsAreaView.swift:118-175`
- Test: `Tests/ClipKnotUITests/AreaTableTests.swift`

**Interfaces:**
- Consumes: `AreaTableStyle`, `AreaPrimaryCell`.
- Produces: `AreaTable.init(area:style: AreaTableStyle = .roomy, …)` (all other parameters as today); `enum AreaNoSortKey: String, Hashable, Codable { case none }` and a convenience initializer without `defaultSort`/`onSort` for tables with no sortable column.

- [ ] **Step 1: Write the failing test** in `AreaTableTests`: `aTableWithoutSortableColumnsKeepsAStableComparator`: `AreaTableSort<Snippet, AreaNoSortKey>(key: .none)` round-trips through `AreaTableStore` like the existing sort test.
- [ ] **Step 2: Run** `./scripts/test.sh --filter AreaTableTests`. Expected: FAIL (`AreaNoSortKey` not defined).
- [ ] **Step 3: Implement** the `style` parameter: apply the table style (`.tableStyle(.inset(alternatesRowBackgrounds: style.alternatesRowBackgrounds))`) and reach the style's row height by giving the first cell's content the style's minimum height (cell padding) rather than an environment value. Add `AreaNoSortKey` and the convenience initializer.
- [ ] **Step 4: Switch the snippets table** to `.roomy`: first column becomes `AreaPrimaryCell(leading: .tile(languageCode), title: <palette title>, subtitle: <topic or nil>, titleStyle: .code)`; remove the separate "Thema" column only if the topic is now the subtitle (keep sortable "Thema" by keeping the column hidden by default through `.defaultVisibility(.hidden)`); keep language, last used and frequency columns.
- [ ] **Step 5: Verify on screen.** Run `./scripts/sandbox.sh start`, `./scripts/sandbox.sh area 2`, `./scripts/sandbox.sh shot snippets-roomy`; compare with `docs`-linked mock-up of plan A. Expected: rows visibly taller than 24 pt, selection rounded, no zebra stripes, code truncated on one line. **If SwiftUI cannot reach the row height, stop and report the measured height to the user before continuing.**
- [ ] **Step 6: Run** `./scripts/test.sh --filter AreaTableTests` and `./scripts/lint.sh`. Expected: PASS.
- [ ] **Step 7: Commit** `feat: give AreaTable a style and move the snippets onto the roomy look`.

### Task 4: Notes, pasteboards and templates on AreaTable

**Files:**
- Modify: `Sources/ClipKnotUI/NotesAreaView.swift:45-80`, `PasteboardsAreaView.swift:83-110`, `TemplatesAreaView.swift:46-66`
- Create: `Sources/ClipKnotUI/AreaRowActionsCell.swift`
- Test: `Tests/ClipKnotUITests/AreaTableTests.swift`

**Interfaces:**
- Consumes: `AreaTable` unsorted initializer, `AreaPrimaryCell`, `AreaDateCell`, `EntryRowButton`, `AreaEmptyState`.
- Produces: `struct AreaRowActionsCell<Actions: View>: View` that shows its buttons in a narrow trailing column (fixed width, no header title).

- [ ] **Step 1: Write the failing test**: `rowActionsColumnHasAFixedWidth` on a new `AreaColumnWidth.actions` preset (min equals max); update `everyWidthPresetIsOrderedFromMinimumToMaximum` to include it.
- [ ] **Step 2: Run** `./scripts/test.sh --filter AreaTableTests`. Expected: FAIL.
- [ ] **Step 3: Implement** `AreaColumnWidth.actions` and `AreaRowActionsCell`.
- [ ] **Step 4: Migrate notes**: first column `AreaPrimaryCell(leading: .dot(paper colour), title: note title)`, then `AreaDateCell` "Geändert", then the actions cell with the existing `rowAction` switch. Keep selection, empty state and context menu bindings as they are.
- [ ] **Step 5: Migrate pasteboards**: `AreaPrimaryCell(leading: .symbol("rectangle.stack"), title: name, subtitle: countLabel)`, "Geändert" is not available in the model, so no date column; actions cell with rename and delete; keep `onDelete: askToDeleteSelected` and the row menu.
- [ ] **Step 6: Migrate templates**: `AreaPrimaryCell(leading: .symbol("doc.text"), title: name)` plus actions cell with delete; keep `onDelete` and the menu that asks without selecting.
- [ ] **Step 7: Remove `AreaList`** and its now unused code if no view uses it any more (`grep -rn "AreaList(" Sources`); keep `AreaEmptyState`, moving it to its own file `AreaEmptyState.swift` if `AreaList.swift` is deleted.
- [ ] **Step 8: Verify on screen** with `./scripts/sandbox.sh area 3`, `area 4`, `area 5` and `shot` each; check selection, empty state (`start --fresh`), delete key and context menu. Expected: same look as snippets, nothing cut off.
- [ ] **Step 9: Run** `./scripts/test.sh` and `./scripts/lint.sh`. Expected: PASS.
- [ ] **Step 10: Commit** `refactor: move notes, pasteboards and templates onto AreaTable`.

### Task 5: Clipboard list adopts the metrics

**Files:**
- Modify: `Sources/ClipKnotUI/ClipboardAreaView.swift:121-145`, `Sources/ClipKnotUI/EntryRowLayout.swift`, `ClipboardEntryRowView` (find with `grep -rn "struct ClipboardEntryRowView" Sources`)
- Test: `Tests/ClipKnotUITests/EntryRowMetricsTests.swift`

**Interfaces:**
- Consumes: `AreaTableStyle.roomy`.
- Produces: `EntryRowMetrics.iconSide` and `rowHeight` derived from `AreaTableStyle.roomy.leadingSide` and `rowHeightWithSubtitle`, so the list and the tables cannot drift apart.

- [ ] **Step 1: Write the failing test** in `EntryRowMetricsTests`: `entryRowMetricsFollowTheRoomyStyle`: `EntryRowMetrics.iconSide == AreaTableStyle.roomy.leadingSide` and `EntryRowMetrics.rowHeight == AreaTableStyle.roomy.rowHeightWithSubtitle`.
- [ ] **Step 2: Run** `./scripts/test.sh --filter EntryRowMetricsTests`. Expected: FAIL (rowHeight is 32).
- [ ] **Step 3: Implement** the derived metrics; keep the day headers and `ForEach(model.groups)` structure; set the row insets and selection so the list matches the tables (8 pt inset from the pane edge, rounded selection).
- [ ] **Step 4: Verify on screen** `./scripts/sandbox.sh area 1`, `shot clipboard-roomy`; day header "Heute" still present, rows as tall as the other areas.
- [ ] **Step 5: Run** `./scripts/test.sh` and `./scripts/lint.sh`. Expected: PASS.
- [ ] **Step 6: Commit** `refactor: align the clipboard list with the roomy row metrics`.

### Task 6: Docs

**Files:**
- Modify: `docs/design/ui-building-blocks-audit.md`, `docs/design/app-ui.md`, `docs/manual-e2e-checklist.md`

- [ ] **Step 1: Update the audit** rows for list rows and tables (status central, `AreaTableStyle`, `AreaPrimaryCell`) and remove `AreaList` if deleted.
- [ ] **Step 2: Update `app-ui.md`** visual rules: row height, cell spacing, selection shape, when to choose `.compact` versus `.roomy`.
- [ ] **Step 3: Add manual checks** to the checklist: each list area looks alike, selection rounded, column widths and sort order survive a restart.
- [ ] **Step 4: Run** `./scripts/test.sh`. Expected: PASS (docs-drift check passes in CI).
- [ ] **Step 5: Commit** `docs: describe the area table styles`.
