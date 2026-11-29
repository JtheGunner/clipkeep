# CLIPK-84 Scriptable Interface Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A `clipknot` command-line tool that talks to the running app over a local Unix socket and offers `search`, `get`, `add`, `copy` and `filters`, switched off by default and never returning secrets.

**Architecture:** A Foundation-only target `ClipKnotWire` holds the request/reply types and the line framing shared by client and server. `ClipKnotCore` gets a `ScriptCommandHandler` (pure, testable) and a `ScriptSocketServer`. The app starts the server only while a Settings switch is on. The CLI is a thin client in its own executable target, copied into the bundle by `scripts/bundle-app.sh`.

**Tech Stack:** Swift 6, SwiftPM (`Package.swift`), XCTest-style tests as in `Tests/ClipKnotCoreTests`, POSIX sockets via Foundation/Darwin.

**Spec:** `docs/plans/CLIPK-84-design.md`

## Global Constraints

- macOS 14+, Swift tools 6.0, no new package dependencies.
- The CLI target depends on `ClipKnotWire` only (Foundation), never on `ClipKnotCore`.
- Commands: `search`, `get`, `add`, `copy`, `filters`. Output plain text, `--json` for JSON. Exit codes: `0` ok, `1` error, `2` usage, `3` interface off or app not running.
- `search` limit default 20, maximum 100. Input text maximum 1 MB. Ids are positive integers. Request timeout 5 s.
- Socket directory mode `0700`, socket mode `0600`, inside the ClipKnot Application Support folder; the path must stay under 104 bytes.
- Error replies carry a code and a fixed message only: `interface off`, `not found`, `secret`, `invalid argument`, `too large`. Never query, text or filter body.
- Secrets are identified by `ContentKind.secret`; they are listed with their placeholder only, refused by `get` and `copy`.
- `copy` writes through `OwnCopyWriter` so the watcher skips it (`SkipReason.ownCopy`). `add` goes through `CapturePipeline.process` and does not touch the system pasteboard.
- User-facing German texts follow the existing Settings texts; code, comments, docs in English. Git artifacts in English.

## Review Focus

- A query made of FTS5 metacharacters (`"`, `*`, `AND`, `NEAR(`): returns results or an empty list, never a server error.
- `get` or `copy` on an id that is a secret, an image, deleted, zero, negative, or larger than `Int64.max`: refused with the right code, no content in the reply.
- `add` of a secret, of a duplicate, of an empty string, of text over 1 MB, and while capture is paused: each gets a defined reply, none echoes the text.
- A stale socket file after a crash, and two clients at once: the server starts anyway and serves them one at a time.
- Switch turned off while a client is connected: the socket disappears and the next call exits `3`.

---

### Task 1: Wire target and protocol types

**Files:**
- Modify: `Package.swift` (add targets `ClipKnotWire` library, `ClipKnotWireTests` test target)
- Create: `Sources/ClipKnotWire/ScriptRequest.swift`, `ScriptReply.swift`, `ScriptLimits.swift`, `ScriptFraming.swift`, `ScriptSocketPath.swift`
- Test: `Tests/ClipKnotWireTests/ScriptWireTests.swift`

**Interfaces:**
- Produces: `public enum ScriptRequest: Codable, Equatable, Sendable` with cases `search(query: String, kind: String?, limit: Int)`, `get(id: Int64, filter: String?)`, `add(text: String)`, `copy(id: Int64, filter: String?)`, `filters`.
- Produces: `public enum ScriptErrorCode: String, Codable, Sendable` (`interfaceOff`, `notFound`, `secret`, `invalidArgument`, `tooLarge`) with `public var message: String` (fixed text, English).
- Produces: `public struct ScriptEntry: Codable, Equatable, Sendable` (`id: Int64`, `kind: String`, `copiedAt: Date`, `preview: String`).
- Produces: `public enum ScriptReply: Codable, Equatable, Sendable` with `entries([ScriptEntry])`, `text(String)`, `added(id: Int64, isDuplicate: Bool)`, `notStored(reason: String)`, `copied`, `filters([String])`, `failure(ScriptErrorCode)`.
- Produces: `public enum ScriptLimits` (`maximumTextBytes = 1_000_000`, `defaultSearchLimit = 20`, `maximumSearchLimit = 100`, `requestTimeoutSeconds = 5`).
- Produces: `public enum ScriptFraming { static func encode<T: Encodable>(_ value: T) throws -> Data; static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T }` — one JSON object per message, terminated by `\n`; messages over `maximumTextBytes + 4096` are rejected.
- Produces: `public enum ScriptSocketPath { static func url(applicationSupport: URL) -> URL }` returning `<applicationSupport>/ClipKnot/run/clipknot.sock`.

- [ ] **Step 1: Write the failing tests** — `ScriptWireTests`: `requestRoundTrip` for every case; `framingEndsWithNewline`; `framingRejectsOversizedMessage` (decode of `maximumTextBytes + 4097` bytes throws); `errorMessagesContainNoPlaceholders` (each `message` is non-empty and has no `%`); `socketPathUnderLimit` (path for `/Users/<64 chars>/Library/Application Support` is shorter than 104 bytes, else the test documents the shortening `url` applies).
- [ ] **Step 2: Run** `swift test --filter ScriptWireTests` — expect FAIL (target missing).
- [ ] **Step 3: Implement** the types above in `Sources/ClipKnotWire`, and register both targets in `Package.swift`. `ScriptSocketPath` also exposes `static let fileName = "clipknot.sock"`, so a server and a client can bind and connect relative to the directory (`chdir` or `/dev/fd` style) when the full path would pass 104 bytes; how is the builder's call, and `socketPathUnderLimit` documents it.
- [ ] **Step 4: Run** `swift test --filter ScriptWireTests` — expect PASS.
- [ ] **Step 5: Commit** `git add Package.swift Sources/ClipKnotWire Tests/ClipKnotWireTests && git commit -m "feat: add the wire types of the scriptable interface"`

### Task 2: Command handler, read side (`search`, `get`, `filters`)

**Files:**
- Modify: `Package.swift` (`ClipKnotCore` depends on `ClipKnotWire`)
- Create: `Sources/ClipKnotCore/Script/ScriptCommandHandler.swift`, `Sources/ClipKnotCore/Script/ScriptEntryReader.swift`
- Test: `Tests/ClipKnotCoreTests/ScriptCommandHandlerReadTests.swift`

**Interfaces:**
- Consumes: Task 1 types; `SearchService.search(_:filter:)`, `SearchFilter`, `CustomFilterStore.load().filters`, `CustomFilter.apply(to:) throws`, `ContentKind`.
- Produces: `public struct ScriptCommandHandler: Sendable` with `public init(database: Database, search: SearchService, filters: @escaping @Sendable () throws -> [CustomFilter], capture: ..., clipboard: ...)` (the last two are added in Task 3; until then pass defaults) and `public func handle(_ request: ScriptRequest) -> ScriptReply`.
- Produces: `ScriptEntryReader.text(forID:) throws -> (kind: ContentKind, text: String)?` reading `contents` by id, excluding rows with `deleted_at` set.

- [ ] **Step 1: Write failing tests** using `TemporaryDatabase`: `searchReturnsPreviewsNewestFirst`, `searchListsSecretsWithPlaceholderOnly` (insert via `ContentStore.record(text:kind: .secret)`; reply preview equals the stored placeholder), `searchClampsLimitAboveMaximum` (limit 500 → at most 100), `searchRejectsUnknownKind` (`invalidArgument`), `searchSurvivesFTSMetacharacters` (queries `"`, `*`, `a AND`, `NEAR(` return `entries`), `getReturnsText`, `getAppliesNamedFilter`, `getUnknownFilterIsInvalidArgument`, `getRefusesSecret` (`failure(.secret)`, reply contains no stored text), `getRefusesImage`, `getUnknownIDIsNotFound`, `getDeletedEntryIsNotFound`, `filtersListsNames`.
- [ ] **Step 2: Run** `swift test --filter ScriptCommandHandlerReadTests` — expect FAIL.
- [ ] **Step 3: Implement** `handle` for the three read commands. Validate before touching the database: id > 0, filter name exact match, kind in `ContentKind.allCases.map(\.rawValue)`, `limit` clamped to `1...maximumSearchLimit`. Map `CustomFilterError` to `invalidArgument`/`tooLarge`; any other error to `invalidArgument` without its description.
- [ ] **Step 4: Run** the same filter — expect PASS.
- [ ] **Step 5: Commit** `git commit -m "feat: add the read commands of the scriptable interface"`

### Task 3: Command handler, write side (`add`, `copy`)

**Files:**
- Modify: `Sources/ClipKnotCore/Script/ScriptCommandHandler.swift`
- Create: `Sources/ClipKnotCore/Script/ScriptClipboard.swift`
- Test: `Tests/ClipKnotCoreTests/ScriptCommandHandlerWriteTests.swift`

**Interfaces:**
- Consumes: Task 2 handler; `CapturePipeline.process(_:source:at:) throws -> CaptureOutcome`, `PasteboardSnapshot(changeCount:types:text:...)`, `CopyContext()`, `OwnCopyWriter.copy(_:flavours:) -> Bool`.
- Produces: `public protocol ScriptClipboard: Sendable { func write(_ text: String) -> Bool }` and `public struct SystemScriptClipboard: ScriptClipboard` backed by `OwnCopyWriter`.
- Produces: handler init parameters `pipeline: CapturePipeline` and `clipboard: any ScriptClipboard`.

- [ ] **Step 1: Write failing tests** with a recording fake `ScriptClipboard`: `addStoresNewEntry` (`added(id:, isDuplicate: false)`), `addReportsDuplicate` (same text twice → same id, `isDuplicate: true`), `addParksSecretWithoutEchoingIt` (reply `notStored`, encoded reply does not contain the secret text), `addRespectsPause` (`CaptureControl(paused: true)` → `notStored`), `addRejectsEmptyAndOversizedText` (`invalidArgument`, `tooLarge`), `addNeverWritesToClipboard` (fake records zero writes), `copyWritesPlainText`, `copyAppliesFilter`, `copyRefusesSecretAndImage`, `copyFailureIsInvalidArgumentFree` (fake returns false → `failure(.invalidArgument)`).
- [ ] **Step 2: Run** `swift test --filter ScriptCommandHandlerWriteTests` — expect FAIL.
- [ ] **Step 3: Implement** `add` by building a `PasteboardSnapshot` with `text`, calling the pipeline with an empty `CopyContext`, and mapping `CaptureOutcome` (`recorded` → `added`, compare the entry's occurrence count to detect a duplicate; `skipped(.secret)` and other skips → `notStored(reason:)` with the `SkipReason` raw value). Implement `copy` through the reader, the optional filter and `ScriptClipboard`.
- [ ] **Step 4: Run** the same filter — expect PASS.
- [ ] **Step 5: Commit** `git commit -m "feat: add the write commands of the scriptable interface"`

### Task 4: Socket server

**Files:**
- Create: `Sources/ClipKnotCore/Script/ScriptSocketServer.swift`, `Sources/ClipKnotCore/Script/ScriptInterfaceSwitch.swift`
- Test: `Tests/ClipKnotCoreTests/ScriptSocketServerTests.swift`, `Tests/ClipKnotCoreTests/ScriptInterfaceSwitchTests.swift`

**Interfaces:**
- Consumes: `ScriptCommandHandler.handle`, `ScriptFraming`, `ScriptSocketPath`, `SettingsStore.bool/set(_:for:)`.
- Produces: `public final class ScriptSocketServer: @unchecked Sendable` with `init(socketURL: URL, handler: ScriptCommandHandler)`, `func start() throws`, `func stop()`.
- Produces: `public final class ScriptInterfaceSwitch: @unchecked Sendable` modelled on `ModuleSwitches`: `init(settings: SettingsStore) throws`, `init(isOn: Bool = false)`, `var isOn: Bool`, `func setOn(_ value: Bool) throws`, `func observe(_:)`. Settings key `scriptInterface.enabled`; only a stored `"1"` means on.

- [ ] **Step 1: Write failing tests** — server: `serverAnswersOneRequestPerConnection` (connect with a plain `AF_UNIX` client, send a framed `filters`, read the reply), `socketAndDirectoryHavePrivateModes` (`0600` / `0700`), `staleSocketFileIsReplaced`, `stopRemovesTheSocketFile`, `twoClientsAreServedOneAfterTheOther`, `silentClientIsDroppedAfterTimeout` (use a shortened timeout parameter), `oversizedRequestIsRejectedWithoutReply`, `garbageRequestGetsInvalidArgument`. Switch: `defaultsToOff`, `persistsOn`, `damagedValueMeansOff`, `observersRunOnChange`.
- [ ] **Step 2: Run** `swift test --filter ScriptSocket` and `--filter ScriptInterfaceSwitch` — expect FAIL.
- [ ] **Step 3: Implement** the server with a private `DispatchQueue`, `socket/bind/listen`, `umask`-safe creation (create the directory with `0700`, `chmod` the socket to `0600` right after bind), a read loop bounded by the framing limit and `requestTimeoutSeconds` (`SO_RCVTIMEO`), one handled request per accepted connection, and `unlink` on stop. Implement the switch.
- [ ] **Step 4: Run** the same filters — expect PASS.
- [ ] **Step 5: Commit** `git commit -m "feat: add the socket server and the switch of the scriptable interface"`

### Task 5: App wiring and Settings switch

**Files:**
- Modify: `Sources/ClipKnot/AppDelegate.swift` (build handler, server and switch next to `ModuleSwitches`; start the server when the switch is on and on every change; stop on quit)
- Modify: `Sources/ClipKnotUI/SettingsServices.swift`, `SettingsModel.swift`, `SettingsPrivacySections.swift` (a section "Skript-Schnittstelle" with a toggle and a German explanation naming the same-user limit)
- Modify: `Sources/ClipKnotUI/HelpTexts.swift` (help text for the switch)
- Test: `Tests/ClipKnotUITests/SettingsModelTests.swift`

**Interfaces:**
- Consumes: `ScriptInterfaceSwitch`, `ScriptSocketServer`.
- Produces: `SettingsModel.isScriptInterfaceOn: Bool` and `func setScriptInterface(_ on: Bool)` (an error is surfaced like the other switches in the model).

- [ ] **Step 1: Write failing tests** in `SettingsModelTests`: `scriptInterfaceStartsOff`, `switchingOnPersistsAndNotifies`, `saveFailureKeepsTheSwitchOff` (follow the existing module-switch tests in that file).
- [ ] **Step 2: Run** `swift test --filter SettingsModelTests` — expect FAIL.
- [ ] **Step 3: Implement** the model members and the section view following the neighbouring sections; wire `AppDelegate` so a failing `start()` is logged (error description only) and the switch stays visibly on with an error notice, as the other services do.
- [ ] **Step 4: Run** `swift test --filter SettingsModelTests` — expect PASS; then `swift build` — expect success.
- [ ] **Step 5: Commit** `git commit -m "feat: add the Settings switch for the scriptable interface"`

### Task 6: The `clipknot` command-line tool

**Files:**
- Modify: `Package.swift` (library `ClipKnotCommandLine`, executable `clipknot`, test target `ClipKnotCommandLineTests`; all depend on `ClipKnotWire` only)
- Create: `Sources/ClipKnotCommandLine/ArgumentParser.swift`, `ReplyFormatter.swift`, `SocketClient.swift`, `Sources/clipknot/main.swift`
- Test: `Tests/ClipKnotCommandLineTests/ArgumentParserTests.swift`, `ReplyFormatterTests.swift`, `SocketClientTests.swift`

**Interfaces:**
- Consumes: `ScriptRequest`, `ScriptReply`, `ScriptFraming`, `ScriptSocketPath`.
- Produces: `public func parse(_ arguments: [String]) -> Result<(ScriptRequest, json: Bool), UsageError>`; `public func format(_ reply: ScriptReply, json: Bool) -> (stdout: String, exitCode: Int32)`; `public struct SocketClient { init(socketURL: URL); func send(_ request: ScriptRequest) throws -> ScriptReply }` throwing `ClientError.unavailable` when the socket does not exist or refuses.

- [ ] **Step 1: Write failing tests** — parser: `searchWithOptions`, `getWithFilter`, `addFromArgumentAndFromStdinFlag`, `copyRequiresPositiveID`, `rejectsUnknownCommandAndMissingArguments` (usage error → exit `2`), `rejectsNonNumericAndOverflowingIDs`. Formatter: `plainSearchLines`, `jsonOutputIsValidJSON`, `failureMapsToExitOne`, `interfaceOffMapsToExitThree`. Client: `unavailableWhenNoSocket` (maps to exit `3` with the message "ClipKnot is not running or the script interface is off"), `roundTripAgainstFakeServer`.
- [ ] **Step 2: Run** `swift test --filter ClipKnotCommandLineTests` — expect FAIL.
- [ ] **Step 3: Implement** parser, formatter and client; `main.swift` wires them, reads stdin for `add --stdin` (limited to `maximumTextBytes + 1` to detect oversize), prints to stdout, errors to stderr.
- [ ] **Step 4: Run** `swift test --filter ClipKnotCommandLineTests` — expect PASS; `swift build -c release --product clipknot` — expect success.
- [ ] **Step 5: Commit** `git commit -m "feat: add the clipknot command-line tool"`

### Task 7: Bundling, documentation and end-to-end check

**Files:**
- Modify: `scripts/bundle-app.sh` (copy `clipknot` to `Contents/MacOS/clipknot`, stamp with `vtool` like the app binary, covered by the existing `codesign --deep`)
- Modify: `README.md` (feature row, command reference with examples, Privacy section: the interface is off by default, same-user limit, secrets never returned; update the "no network" wording only if it changes — it does not)
- Modify: `docs/manual-e2e-checklist.md` (switch off → `clipknot filters` exits 3; switch on → `search`, `get`, `add`, `copy`; secret refused; app quit → exit 3)
- Modify: `docs/design/app-ui.md` if it lists the Settings sections

- [ ] **Step 1: Extend `bundle-app.sh`** and run `scripts/bundle-app.sh`; verify `codesign --verify --deep --strict` passes and `Contents/MacOS/clipknot` exists.
- [ ] **Step 2: Write the README and checklist updates.**
- [ ] **Step 3: Full verification:** `swift build`, `swift test`, the repo's formatter/linter as in `docs/ci-runner.md`; expect all green. Run the manual checklist items against the sandbox start mode from CLIPK-114 without writing to real data.
- [ ] **Step 4: Commit** `git commit -m "docs: document the scriptable interface and bundle the CLI"`
