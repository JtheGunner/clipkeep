# CLIPK-97: Modern app window — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn ClipKnot from a menu-bar dropdown with loose windows into one SwiftUI application with a main window, a Dock icon and a slim dropdown.

**Architecture:** A new SwiftUI library target `ClipKnotUI` holds the navigation model and all views; the `ClipKnot` executable becomes a SwiftUI `App` that keeps `AppDelegate` through `NSApplicationDelegateAdaptor`. The existing capture pipeline, database, hot keys and `ClipKnotCore` stay untouched. Areas move into the main window one issue at a time, each deleting its old window controller.

**Tech Stack:** Swift 6 (SwiftPM), SwiftUI with `@Observable`, AppKit shells (`NSStatusItem`, `NSPanel`), Swift Testing, macOS 14.

**Spec:** `docs/plans/CLIPK-97-design.md`

## Scope of this plan

The epic is delivered as six child issues (design, "Order of work"). Only the first two can be planned in task-level detail now: the areas, settings and dropdown depend on the navigation pattern the research (Task 1) fixes. The later children get their own plan, written when the previous child has merged. Their deliverables are listed at the end so the sequence is fixed.

Tasks 1 to 6 below make up child issues 1 and 2.

## Global Constraints

- Deployment target is macOS 14 (`platforms: [.macOS(.v14)]` in `Package.swift`); `@Observable`, `NavigationSplitView` and `Window` scenes are available, anything newer is not.
- The project stays a SwiftPM package (`swift-tools-version: 6.0`); the app bundle is still assembled by `scripts/bundle-app.sh`. No `.xcodeproj` is added and there is no UI-test target.
- SwiftUI views and models live in the library target `ClipKnotUI` so previews work.
- User-facing text is German; identifiers, comments and docs are English.
- Existing `UserDefaults` keys keep their names. New window state uses new keys.
- No release is tagged until the epic is complete; each child merges on its own and leaves the app working.
- `scripts/test.sh` stays green on every commit; run the minimum relevant tests while iterating and the full suite before handing off.

## Review Focus

- Closing the main window (red button, ⌘W) must not quit the app or stop capture; only the dropdown's quit item and ⌘Q do.
- Clicking the Dock icon with no window open opens it; with a window open it brings that one forward. A second main window never appears.
- A stored selected area the app does not know (a raw value from another version or a corrupted default) falls back to the default area instead of crashing or showing a blank detail pane.
- Starting the app (including at login) must not pop the main window open in front of the user's work; it starts in the menu bar as it does today.
- ⌘, selects the Settings item in the main window; there is no second Settings window and no duplicate "Settings…" menu item.

---

### Task 1: Design research and design system (child issue 1)

**Files:**
- Create: `docs/design/app-ui.md`

**Interfaces:**
- Produces: the decisions Tasks 2 to 6 and all later children rely on — navigation pattern, window anatomy, and the two open choices below.

- [ ] **Step 1: Research the references.** Read the Apple HIG pages for sidebars, split views, toolbars, windows, settings and the menu bar, and study Raycast, Pearcleaner (source on GitHub) and Mail. Capture for each: window structure, how areas are navigated, where settings live, toolbar content, empty states.
- [ ] **Step 2: Write `docs/design/app-ui.md`** with these sections: *References* (what was taken from each, with links), *Window anatomy* (sidebar, content, toolbar, per-area list/detail rule), *Sidebar areas and order* (history, snippets, notes, pasteboards, templates, import, settings), *Visual rules* (spacing, typography, colours, icons using SF Symbols), *Decisions* (below).
- [ ] **Step 3: Record two decisions in the document.** (a) The menu-bar item stays an `NSStatusItem` or becomes `MenuBarExtra`; the default is to keep `NSStatusItem` unless `MenuBarExtra` can show the paused icon and the seven dropdown entries without regressions. (b) Whether the settings area uses grouped sections in one scrolling form or a second-level list.
- [ ] **Step 4: Commit** `docs: add the app UI design research (CLIPK-97)`.

Done when the document names the sidebar areas and order, both decisions, and links its sources. Later tasks adapt to its decisions where they differ from the defaults used here.

---

### Task 2: `ClipKnotUI` target and `AppArea` (child issue 2)

**Files:**
- Modify: `Package.swift` (add target `ClipKnotUI` depending on `ClipKnotCore`; add `ClipKnotUI` to the `ClipKnot` executable's dependencies; add test target `ClipKnotUITests` depending on `ClipKnotUI`)
- Create: `Sources/ClipKnotUI/AppArea.swift`
- Test: `Tests/ClipKnotUITests/AppAreaTests.swift`

**Interfaces:**
- Produces: `public enum AppArea: String, CaseIterable, Identifiable, Sendable` with cases `history, snippets, notes, pasteboards, templates, importer, settings` in sidebar order; `public var id: String`; `public var title: String` (German: "Verlauf", "Snippets", "Notizen", "Pasteboards", "Templates", "Import", "Einstellungen"); `public var symbolName: String` (an SF Symbol name); `public static let `default`: AppArea = .history`.

- [ ] **Step 1: Write the failing test** `AppAreaTests`: `allCasesAreInSidebarOrder` (settings is last), `titlesAreUniqueAndNonEmpty`, `rawValueRoundTrips` (every case via `AppArea(rawValue:)`), `unknownRawValueIsNil` (`AppArea(rawValue: "future")`), `defaultIsHistory`.
- [ ] **Step 2: Run** `scripts/test.sh --filter ClipKnotUITests`. Expected: build failure, `AppArea` undefined.
- [ ] **Step 3: Add the targets and implement `AppArea`** as specified. `importer` carries the raw value `"import"` because `import` is a keyword.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat: add the ClipKnotUI target and the app areas (CLIPK-97)`.

---

### Task 3: `MainWindowState`

**Files:**
- Create: `Sources/ClipKnotUI/MainWindowState.swift`
- Test: `Tests/ClipKnotUITests/MainWindowStateTests.swift`

**Interfaces:**
- Consumes: `AppArea` (Task 2).
- Produces: `@MainActor @Observable public final class MainWindowState` with `public init(defaults: UserDefaults = .standard)`, `public var selectedArea: AppArea { get set }` persisted under the key `mainWindow.selectedArea` (raw value), and `public static let selectedAreaKey: String`.

- [ ] **Step 1: Write the failing tests** using a throwaway `UserDefaults(suiteName:)` per test: `startsOnDefaultArea`, `selectionIsPersisted` (a second `MainWindowState` on the same suite reads the saved area), `unknownStoredValueFallsBack` (store `"future"`, expect `.history`), `storedValueIsNotRewrittenOnInit` (init alone does not write).
- [ ] **Step 2: Run** `scripts/test.sh --filter MainWindowStateTests`. Expected: FAIL, type undefined.
- [ ] **Step 3: Implement** with `selectedArea` writing through to `defaults` in `didSet`.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat: persist the selected main window area (CLIPK-97)`.

---

### Task 4: `MainWindowCoordinator` and the main window view

**Files:**
- Create: `Sources/ClipKnotUI/MainWindowCoordinator.swift`, `Sources/ClipKnotUI/MainWindowView.swift`, `Sources/ClipKnotUI/AreaPlaceholderView.swift`
- Test: `Tests/ClipKnotUITests/MainWindowCoordinatorTests.swift`

**Interfaces:**
- Consumes: `MainWindowState`, `AppArea`.
- Produces: `@MainActor public final class MainWindowCoordinator` with `public let state: MainWindowState`, `public var presentWindow: (() -> Void)?` (set by the scene), and `public func show(_ area: AppArea)` which selects the area and then calls `presentWindow`. `public struct MainWindowView: View` taking a `MainWindowState`: a `NavigationSplitView` whose sidebar lists `AppArea.allCases` with `symbolName` and `title`, and whose detail shows `AreaPlaceholderView(area:)` until an area is migrated.

- [ ] **Step 1: Write the failing tests:** `showSelectsAreaAndPresents` (a recorded closure fires once and `state.selectedArea` equals the argument), `showWithoutPresenterOnlySelects` (no crash, area still selected), `showSelectsBeforePresenting` (inside the closure the area is already set).
- [ ] **Step 2: Run** `scripts/test.sh --filter MainWindowCoordinatorTests`. Expected: FAIL.
- [ ] **Step 3: Implement** the coordinator, `MainWindowView` and the placeholder; add a `#Preview` for `MainWindowView`. Follow the layout fixed in `docs/design/app-ui.md` (Task 1) for toolbar and sidebar width.
- [ ] **Step 4: Run** the tests. Expected: PASS. Open `Package.swift` in Xcode and confirm the preview renders.
- [ ] **Step 5: Commit** `feat: add the main window view and its coordinator (CLIPK-97)`.

---

### Task 5: SwiftUI app lifecycle and Dock icon

**Files:**
- Create: `Sources/ClipKnot/ClipKnotApp.swift`
- Modify: `Sources/ClipKnot/main.swift`, `Sources/ClipKnot/AppDelegate.swift`, `scripts/bundle-app.sh` (remove the `LSUIElement` key)

**Interfaces:**
- Consumes: `MainWindowCoordinator`, `MainWindowView`.
- Produces: `struct ClipKnotApp: App` with a single `Window("ClipKnot", id: "main")` scene showing `MainWindowView`, `@NSApplicationDelegateAdaptor(AppDelegate.self)`, and a `CommandGroup(replacing: .appSettings)` whose "Einstellungen …" item (⌘,) calls `coordinator.show(.settings)`. `AppDelegate` exposes the shared `MainWindowCoordinator` and returns `false` from `applicationShouldTerminateAfterLastWindowClosed`, and shows the window from `applicationShouldHandleReopen`.

- [ ] **Step 1: Check the launch behaviour first.** Replace `main.swift` with a call to `ClipKnotApp.main()`, remove `setActivationPolicy(.accessory)`, and build and run. The main window must not open at launch (Review Focus). If the `Window` scene always opens at launch on macOS 14, instead host `MainWindowView` in an `NSWindow` through `NSHostingController`, owned by the coordinator's `presentWindow`, and keep the scene-free `App` body with an empty `Settings`-less scene set. Record the choice in `docs/design/app-ui.md`.
- [ ] **Step 2: Wire the Dock behaviour:** window close keeps the app running, a Dock click shows the window, and only one window exists. Set `presentWindow` from the scene (`openWindow(id: "main")` plus `NSApp.activate`) or from the host window.
- [ ] **Step 3: Remove `LSUIElement`** from the Info.plist in `scripts/bundle-app.sh`.
- [ ] **Step 4: Verify.** Run `scripts/bundle-app.sh` and `open build/ClipKnot.app`; check the Dock icon, the app menu (About, ⌘, → Einstellungen area, Hide, Quit), that closing the window leaves the menu-bar icon and capture running, and that a copy is still recorded.
- [ ] **Step 5: Commit** `feat: run ClipKnot as a regular SwiftUI app with a Dock icon (CLIPK-97)`.

---

### Task 6: Open the window from the dropdown, window state, checklist

**Files:**
- Modify: `Sources/ClipKnot/StatusItemController.swift` (one new item "ClipKnot öffnen" at the top of the menu calling `coordinator.show(.history)`), `docs/manual-e2e-checklist.md`, `README.md` if it states that the app has no Dock icon

**Interfaces:**
- Consumes: `MainWindowCoordinator.show(_:)`.

- [ ] **Step 1: Add the menu item** and attach the coordinator to `StatusItemController` through the existing `attach(...)` pattern.
- [ ] **Step 2: Persist the window frame.** Confirm the frame is restored after a relaunch; if SwiftUI does not do it for the chosen window host, set a frame autosave name on the `NSWindow`.
- [ ] **Step 3: Update `docs/manual-e2e-checklist.md`:** replace "the app has no Dock icon" with the new Dock and window checks (open from Dock, open from dropdown, close keeps running, selected area and frame restored after relaunch, ⌘, selects Einstellungen).
- [ ] **Step 4: Run** `scripts/test.sh` (full suite). Expected: PASS. Run `scripts/bundle-app.sh` and tick the new checklist items by hand.
- [ ] **Step 5: Commit** `feat: open the main window from the dropdown and restore its state (CLIPK-97)`.

---

## Later child issues (planned after the previous one merges)

| # | Child issue | Deliverable |
|---|---|---|
| 3 | Data layer for the UI | `@Observable` models over the existing `ClipKnotCore` stores (history, snippets, notes, pasteboards, templates, settings); no schema change |
| 4 | Areas, one issue each | History, snippets, notes, pasteboards, templates and import in the main window, each deleting its old window controller; the notes panel and palette stay floating windows with SwiftUI content |
| 5 | Settings | One Settings area with sections for every dropdown setting plus appearance, sequence mode and the paste queue |
| 6 | Dropdown and cleanup | Dropdown reduced to: open history, open snippets, new note, show all notes, pause/resume, settings, quit; remaining old controllers and `StatusItemController` settings logic deleted; docs and checklist updated |

## Self-review

- **Spec coverage:** main window, Dock icon and menu (Tasks 4 to 6), persisted state (3, 6), ⌘, to settings (5), SwiftPM kept and no UI-test target (Global Constraints), design research (1). Areas, data layer, settings and the dropdown are the later children in the table, as the spec's order of work says.
- **Types:** `AppArea` (Task 2), `MainWindowState` (3), `MainWindowCoordinator` and `MainWindowView` (4) are used with the same names in Tasks 5 and 6.
- **Review Focus coverage:** quit-on-close and Dock behaviour are exercised in Task 5 step 2 and 4; unknown stored area in Task 3; launch without window in Task 5 step 1; ⌘, in Task 5 step 4.
