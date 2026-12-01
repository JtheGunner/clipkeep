# Area table styles

## Intent

The list areas (clipboard, snippets, notes, pasteboards, templates) look and feel different:
row heights range from about 24 to 40 pt, the snippets table is dense and truncates code, and
each area spaces its rows differently. The goal is one table building block with a per-view style,
so every list is calm and roomy by default while staying configurable.

## Goals

- One central `AreaTable`; a view chooses a style and its columns, nothing else.
- A first column that can show a primary text, an optional secondary line below it and an
  optional leading icon, next to any number of further columns.
- Roomy defaults: more row height and cell spacing, rounded selection inset from the pane edge,
  no zebra stripes.
- Sort order and column widths stay remembered per area.

## Non-goals

- A header-less list (SwiftUI `Table` always draws a header).
- Replacing the clipboard list: it keeps its day headers ("Heute") and moves to the shared look
  only (row height, spacing, selection), not into `Table`.
- Changing area detail panes or toolbars.

## Approaches considered

1. **Style struct plus shared primary cell around `Table` (chosen).** Smallest step; reuses the
   existing table, tests, sorting and column store.
2. Data-driven column descriptors per area: most central, but heavy generics for little gain.
3. Leave the table as is and add only a cell helper: does not fix the row height and spacing.

## Design

- `AreaTableStyle` with presets `.compact` (single line, about 28 pt) and `.roomy` (about 38 pt,
  about 52 pt with a secondary line); knobs: row height, cell spacing, zebra stripes, icon size.
- `AreaPrimaryCell(leading:title:subtitle:)` as the shared first column; `leading` is a tile with
  a symbol or short text, a colour dot, or nothing.
- `AreaTable(area:style:…)` applies the style; selection shape and spacing are set once.
- Areas: snippets, notes, pasteboards and templates move to `.roomy` tables; the clipboard list
  keeps its grouping and adopts the same metrics.

## Left to the builder

- How to reach the row height for single-line cells in SwiftUI `Table` (cell padding versus
  environment values); verify by sandbox screenshot against the HTML mock-up before rolling out.
- The exact metrics (row height, cell spacing, icon tile size), to be tuned on screen.

## Order of work

1. Spike on the snippets table: style, primary cell, selection; sandbox screenshot.
2. Roll out to notes, pasteboards, templates; align the clipboard list metrics.
3. Tests per step; update `docs/design/ui-building-blocks-audit.md`.
