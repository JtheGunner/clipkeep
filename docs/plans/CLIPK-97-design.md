# CLIPK-97: A modern app window instead of a menu-bar dropdown and loose windows

## Why

ClipKnot has outgrown its menu-bar dropdown. `StatusItemController` builds a menu of about 50 items that holds every setting and every entry point, and each area (history, snippets, templates, import, appearance, notes) opens in its own separate window. The result does not read as one application.

ClipKnot becomes one large, cohesive, modern macOS application. All areas and all settings live in a single main window; the dropdown keeps only the most important entry points. The reference apps named by the product owner are **Raycast**, **Pearcleaner** and Apple **Mail**.

## Goals

- One main window with navigation between the areas: history, snippets, notes, pasteboards, templates, import and appearance. None of them opens as a standalone window any more.
- Settings are an area of the same window (reachable from the navigation and by ⌘,), and contain every configuration that is in the dropdown today, without loss of function.
- The dropdown contains only: open history, open snippets, new note, show all notes, pause/resume capture, settings and quit. Each area entry opens the main window on the matching area. "New note" keeps opening the floating note panel (and its hot key); "show all notes" opens the main window on the notes area.
- ClipKnot is a regular application: Dock icon, its own menu bar with standard menus and shortcuts, window state restored across launches.
- The whole UI is built in SwiftUI. Xcode (opening the SwiftPM package) is the development environment; the package, `scripts/bundle-app.sh` and the release pipeline stay as they are.
- The result follows the Apple Human Interface Guidelines and the conventions of the reference apps: light and dark appearance, keyboard operation, standard menus.

## Non-goals

- New features or new settings. This is a restructuring; behaviour stays.
- Changes to snippet, history or template logic, the data model or sync.
- A new logo or visual identity.
- Rewriting the capture pipeline, the database layer, hot keys or the pasteboard watcher.

## Anti-goals

- A mixed result in which some areas stay in loose windows. Every area ends up in the main window.
- A SwiftUI veneer over unchanged AppKit controllers. The window controllers are replaced, not wrapped.
- Losing data, settings or hot keys during the migration.

## Constraints

- Deployment target is macOS 14 (`Package.swift`), so `@Observable`, `NavigationSplitView`, and the SwiftUI app lifecycle are available.
- The project is a SwiftPM package (`swift-tools-version: 6.0`); the app bundle is assembled by `scripts/bundle-app.sh`, which currently sets `LSUIElement`. There is no checked-in Xcode project and none is added: the package is opened in Xcode for debugging, previews and Instruments, and keeps building from the command line for CI. SwiftUI views live in a library target so previews work.
- A few pieces cannot be pure SwiftUI and stay thin AppKit shells with SwiftUI content: the floating palette panel (a non-activating `NSPanel`), the global hot keys (Carbon), pasting into other apps, and the `NSStatusItem` menu-bar icon if `MenuBarExtra` cannot do what is needed. These are shells, not windows the user manages.
- Everything user-facing stays German; code, comments and docs are English.
- `main` must stay releasable after every merged change.

## Approaches considered

| Approach | Trade-off | Decision |
|---|---|---|
| A. Big bang: new SwiftUI app and every area on one branch, old controllers deleted | One enormous diff (about 7000 lines of UI), nothing runnable for a long time, hard to review | Rejected |
| B. Shell first, then area by area: app lifecycle, Dock icon, main window, then one migration per area that deletes the old window; the dropdown is trimmed last | Many small issues; `main` stays runnable; old and new windows briefly coexist | **Chosen** |
| C. New UI in parallel behind a switch, flip later | Duplicated code and tests for a long time | Rejected |

## Design

### Order of work

The epic is delivered as the following child issues, in this order. Each one merges on its own and leaves the app working.

1. **Design research and design system.** Evaluate Raycast, Pearcleaner, Mail and the HIG (sidebars, split views, toolbars, settings, windows, menu bar). Output: a short document in `docs/` with the navigation pattern, the window anatomy, spacing, typography, colours, icons and the rules for list/detail areas. Decide here whether settings are a sidebar area only or also a ⌘, window, and whether the menu-bar item stays an `NSStatusItem` or becomes `MenuBarExtra`.
2. **App shell.** SwiftUI `App` lifecycle with the existing `AppDelegate` kept through `NSApplicationDelegateAdaptor`; Dock icon (`LSUIElement` removed from `bundle-app.sh`); app menu and standard commands; a main window with a navigation split view and empty area placeholders; persisted selected area and window size.
3. **Data layer for the UI.** `@Observable` models over the existing `ClipKnotCore` stores (history, snippets, notes, pasteboards, templates, settings), so every area reads and writes through one place. No schema changes.
4. **Areas**, one issue each: history, snippets, notes, pasteboards, templates, import and appearance. Each one reproduces the current behaviour in SwiftUI inside the main window and deletes its old window controller.
5. **Settings.** Every setting that lives in the dropdown today moves into a settings area: capture limits, retention, pause, ignored apps and content rules, launch at login, suggestions, restore clipboard, snippet capture, paste queue and sequence mode, secret exceptions, Bitwarden, system permissions (pasteboard, Accessibility, Automation, Safari).
6. **Dropdown and cleanup.** Reduce the dropdown to the five entries, delete `StatusItemController`'s settings logic and the remaining old controllers, update documentation and the manual E2E checklist.

### Behaviour

- Opening the app, clicking the Dock icon or choosing a dropdown entry brings the main window forward on the matching area.
- Closing the window keeps ClipKnot running in the menu bar and capturing; quitting is explicit.
- The selected area, window frame and per-area view preferences are restored on the next launch.

### Calls made by the author

- **Releases.** Child issues merge to `main` as they finish, but no release is tagged until the epic is complete. A release with the Dock icon on and half the areas migrated is not shipped.
- **Settings and appearance.** Appearance is a section of the Settings area, not a separate sidebar area. Settings is one sidebar item with sections. ⌘, selects that item in the main window; there is no separate Settings scene.
- **Dropdown extras.** Pause/resume capture and quit are kept next to the five entries the product owner listed; the menu-bar icon continues to show the paused state. Sequence mode and the paste queue move into settings.
- **Floating panels.** The note panel and the quick palette stay floating windows with SwiftUI content (decided by the product owner for the note panel; the palette follows the same rule). Everything else lives in the main window.
- **Persisted keys.** Existing `UserDefaults` keys and database settings keep their names. The new window state (selected area, frame, per-area view preferences) is stored under new keys. Nothing is renamed or migrated.

## Testing

Each child issue carries tests for the behaviour it changes: model logic is unit-tested in `ClipKnotCoreTests`, and UI flows are covered by unit tests on the view models and the manual E2E checklist (no UI-test target, because there is no app target). `scripts/test.sh` stays green on every merge.

## Left to the builder

- The exact navigation pattern, visual details and the `MenuBarExtra` versus `NSStatusItem` choice come out of the design research.
- Module layout for the new SwiftUI code and the model naming.
- Whether `PaletteController` and `NotePanelController` content is shared with the main-window areas through common SwiftUI views.

