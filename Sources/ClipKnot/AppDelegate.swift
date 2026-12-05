import AppKit
import ClipKnotCore
import ClipKnotUI
import ClipKnotWire
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "capture")

    private var statusItemController: StatusItemController?
    private let mainWindowCoordinator = MainWindowCoordinator(state: MainWindowState())
    private var mainWindowController: MainWindowController?
    private var filterEditor: FilterEditorWindowController?
    private var customFilters: () -> [CustomFilter] = { [] }
    private var mainMenuController: MainMenuController?
    private var watcher: ClipboardWatcher?
    private var bitwarden: BitwardenSync?
    private var palette: PaletteController?
    private let hotKeys = HotKeyRegistry()
    private var quickPaste: QuickPasteController?
    private var notes: NotesController?
    private var modules: ModuleSwitches?
    private var scriptInterface: ScriptInterfaceRunner?
    private var queueController: PasteQueueController?
    /// Lives as long as the app: copies are appended to it while sequence mode is on.
    private let pasteQueue = PasteQueue()
    private let systemContext = SystemContext()
    /// A sandbox run must never register itself as a login item.
    private let launchAtLogin = LaunchAtLoginController(
        service: ProcessInfo.processInfo.environment[Sandbox.environmentKey] == nil
            ? SystemLoginItemService() : SandboxLoginItemService())
    /// Built once the capture is running; handed to the main window when the database is open.
    private var settingsServices = SettingsServices()
    private let secretNotifier = SecretNotifier()

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Before anything reads a preference: settings changed under Clipkeep stay as they were.
        let carriedOver = LegacyDefaultsMigration(keys: [SafariContextSetting.key]).run()
        if !carriedOver.isEmpty {
            Self.logger.info(
                "Carried over Clipkeep preferences: \(carriedOver.joined(separator: ", "), privacy: .public)"
            )
        }
        // The delegate must exist before launch ends to receive the action that started the app.
        secretNotifier.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The window itself is only created when someone asks for it, so launching (also at
        // login) stays quiet; only the menu bar item is there until the window opens.
        mainWindowController = MainWindowController(coordinator: mainWindowCoordinator)
        let menuController = MainMenuController(coordinator: mainWindowCoordinator)
        mainMenuController = menuController
        NSApp.mainMenu = menuController.makeMainMenu()
        statusItemController = StatusItemController(mainWindow: mainWindowCoordinator)
        startCapture()
    }

    /// Closing the main window must not stop the capture running behind it.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// A click on the Dock icon opens the window on the area it showed last.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
        -> Bool
    {
        mainWindowCoordinator.show(mainWindowCoordinator.state.selectedArea)
        return false
    }

    /// Saves what can be saved and asks once before anything else would be lost.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let unsaved = mainWindowCoordinator.services.saveBeforeQuit(
            noteWindows: notes?.editors ?? [])
        guard let summary = unsaved.summary else { return .terminateNow }
        return confirmsDiscarding(summary) ? .terminateNow : .terminateCancel
    }

    /// The first button, "Abbrechen", is the default one.
    private func confirmsDiscarding(_ summary: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Ungespeicherte Änderungen verwerfen?"
        alert.informativeText =
            "Nicht gespeichert: \(summary). Beim Beenden gehen diese Änderungen verloren."
        alert.addButton(withTitle: "Abbrechen")
        alert.addButton(withTitle: "Verwerfen und beenden").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    func applicationWillTerminate(_ notification: Notification) {
        watcher?.stop()
        notes?.flush()
        scriptInterface?.shutdown()
        MaintenanceScheduler.stop()
        lockBitwardenBeforeExit()
        OwnCopyWriter().clearSecret()
    }

    /// Opens the database off the main thread (the Keychain may prompt). Without a database the
    /// app keeps running, shows the problem in its menu and records nothing.
    private func startCapture() {
        let tracker = FrontmostApplicationTracker()
        let systemContext = self.systemContext
        let notifier = secretNotifier
        let pasteQueue = self.pasteQueue
        Task.detached(priority: .utility) { [weak self] in
            do {
                let database = try AppDatabase.open()
                let control = try CaptureControl(settings: SettingsStore(database: database))
                let store = ContentStore(database: database)
                // One instance for every parker: it caches the Keychain item, so a second
                // instance would overwrite what the first one stored.
                // The database opened, so the sandbox variable is either absent or valid.
                let vault: any SecretVault =
                    ((try? Sandbox(environment: ProcessInfo.processInfo.environment)) ?? nil)
                        == nil
                    ? KeychainSecretVault(
                        previousService: LegacyNames.bundleIdentifier + ".parked-secrets")
                    : InMemorySecretVault()
                let parker = SecretParker(
                    database: database, store: store, vault: vault,
                    onError: { error in
                        Self.logger.error(
                            "Parking a secret failed: \(String(describing: error), privacy: .public)"
                        )
                    },
                    onParked: { notifier.secretParked($0) },
                    onParkFailed: { notifier.secretNotParked() })
                // Before capture starts: remove Keychain items left behind by an interrupted park.
                do {
                    _ = try parker.reconcile()
                } catch {
                    Self.logger.error(
                        "Reconciling parked secrets failed: \(String(describing: error), privacy: .public)"
                    )
                }
                let bitwarden = BitwardenSync(client: BitwardenCLIClient(), parker: parker)
                notifier.setUndoHandler { id in
                    do {
                        try await bitwarden.markNotSecret(id: id)
                        return true
                    } catch {
                        Self.logger.error(
                            "Undo failed: \(String(describing: error), privacy: .public)")
                        return false
                    }
                }
                // A snippet setting problem must not stop the clipboard history: collection stays off.
                let snippetControl = SnippetCaptureControl.loadOrDisabled(
                    settings: SettingsStore(database: database),
                    onError: { error in
                        Self.logger.error(
                            "Snippet capture disabled: \(String(describing: error), privacy: .public)"
                        )
                    })
                let modules = ModuleSwitches.loadOrAllOn(
                    settings: SettingsStore(database: database),
                    onError: { error in
                        Self.logger.error(
                            "Module switches not read, all stay on: \(String(describing: error), privacy: .public)"
                        )
                    })
                snippetControl.modules = modules
                let pasteControl = PasteControl.loadOrDefault(
                    settings: SettingsStore(database: database),
                    onError: { error in
                        Self.logger.error(
                            "Paste setting not loaded: \(String(describing: error), privacy: .public)"
                        )
                    })
                let captureLimits = CaptureLimits.loadOrDefault(
                    settings: SettingsStore(database: database),
                    onError: { error in
                        Self.logger.error(
                            "Capture limits not loaded: \(String(describing: error), privacy: .public)"
                        )
                    })
                let clipboardRetention = ClipboardRetention.loadOrDefault(
                    settings: SettingsStore(database: database), database: database,
                    onError: { error in
                        Self.logger.error(
                            "Retention setting not loaded: \(String(describing: error), privacy: .public)"
                        )
                    })
                let imageTextControl = ImageTextControl.loadOrDefault(
                    settings: SettingsStore(database: database),
                    onError: { error in
                        Self.logger.error(
                            "Image text setting not loaded: \(String(describing: error), privacy: .public)"
                        )
                    })
                let imageTextIndexer = ImageTextIndexer(
                    database: database, recognizer: VisionTextRecognizer(),
                    control: imageTextControl,
                    textGuard: ImageTextGuard(control: control))
                let imageTextWorker = ImageTextWorker(indexer: imageTextIndexer)
                let snippetStore = SnippetStore(database: database)
                let snippetPromoter = SnippetPromoter(database: database, store: snippetStore)
                let snippetCapture = SnippetCapture(
                    store: snippetStore, control: snippetControl,
                    onError: { error in
                        // Never log copied content, only the error.
                        Self.logger.error(
                            "Snippet capture failed: \(String(describing: error), privacy: .public)"
                        )
                    })
                let pipeline = CapturePipeline(
                    store: store, secretSink: parker,
                    contextDetails: ContextReader(
                        environment: systemContext.environment,
                        readsSafari: { SafariContextSetting.isEnabled }),
                    control: control, snippets: snippetCapture, limits: captureLimits,
                    onRecorded: { pasteQueue.appendCopy($0) },
                    onImageRecorded: { imageTextWorker.schedule(contentID: $0.contentID) })
                let poller = ClipboardPoller(
                    pasteboard: SystemPasteboard(), source: tracker,
                    pipeline: pipeline,
                    onError: { error in
                        // Never log copied content, only the error.
                        Self.logger.error(
                            "Capture failed: \(String(describing: error), privacy: .public)")
                    })
                let copyNotification = CopyNotificationControl.loadOrOn(
                    settings: SettingsStore(database: database),
                    onError: { error in
                        Self.logger.error(
                            "Copy notification setting not loaded: \(String(describing: error), privacy: .public)"
                        )
                    })
                let copyConfirmation = CopyConfirmation(
                    control: copyNotification, delivery: SystemNotificationDelivery())
                // The very pipeline of the capture, secret sink included: `add` parks secrets.
                let scriptInterface = Self.makeScriptInterface(
                    database: database, pipeline: pipeline,
                    isException: { parker.isException($0) },
                    onCopied: { copyConfirmation.copied($0) })
                let watcher = ClipboardWatcher(poller: poller)
                watcher.start()
                // The images stored before text recognition existed are read in the background.
                imageTextWorker.startBackfill()
                await MaintenanceScheduler.start(
                    database: database, clipboardRetention: clipboardRetention)
                let imageStore = ContentStore(database: database, sessions: nil)
                let loadImage: @Sendable (Int64) throws -> PasteboardImage? = {
                    try imageStore.image(contentID: $0)
                }
                let settings = SettingsStore(database: database)
                let flavourStore = FlavourStore(database: database)
                let loadFlavours: @Sendable (Int64) throws -> [String: Data] = {
                    try flavourStore.flavours(contentID: $0)
                }
                let textImporter = TextImporter(
                    database: database,
                    // Its own parker: an import of many secrets must not raise one
                    // notification per secret.
                    secretSink: SecretParker(
                        database: database,
                        store: ContentStore(database: database, sessions: nil),
                        vault: vault,
                        onError: { error in
                            Self.logger.error(
                                "Parking an imported secret failed: \(String(describing: error), privacy: .public)"
                            )
                        }))
                await self?.captureStarted(
                    watcher, control: control, snippetControl: snippetControl, modules: modules,
                    pasteControl: pasteControl, captureLimits: captureLimits,
                    imageText: imageTextIndexer, imageTextWorker: imageTextWorker,
                    clipboardRetention: clipboardRetention,
                    scriptInterface: scriptInterface, copyNotification: copyNotification,
                    bitwarden: bitwarden, secrets: parker,
                    search: PaletteSearch(
                        database: database, pasteboardsEnabled: { modules.isEnabled(.pasteboards) }),
                    loadImage: loadImage, loadFlavours: loadFlavours,
                    suggestions: PasteSuggestions(database: database, control: pasteControl),
                    shortcuts: ShortcutStore(settings: settings),
                    lastFilter: LastFilterStore.loadOrEmpty(settings: settings) { error in
                        Self.logger.error(
                            "Reading the last filter failed: \(String(describing: error), privacy: .public)"
                        )
                    },
                    quickPasteSource: QuickPasteSource(database: database),
                    snippets: snippetStore,
                    templates: TemplateStore(database: database),
                    snippetPromoter: snippetPromoter,
                    appearance: AppearanceStore(settings: SettingsStore(database: database)))
                let noteStore = NoteStore(database: database)
                await self?.notesAvailable(noteStore)
                await self?.databaseOpened(
                    database,
                    clipboard: ClipboardServices(
                        secrets: parker, bitwarden: bitwarden, promoter: snippetPromoter,
                        notes: noteStore, loadImage: loadImage, loadFlavours: loadFlavours),
                    importer: textImporter, copyConfirmation: copyConfirmation)
            } catch {
                Self.logger.error(
                    "Capture disabled: \(String(describing: error), privacy: .public)")
                // A Shortcuts action waiting for the database fails at once.
                ScriptActions.shared.markUnavailable()
                await self?.captureFailed(error)
            }
        }
    }

    /// Builds the scriptable interface: handler, socket server and the runner that follows the
    /// Settings switch. The Shortcuts actions get the same handler and switch. A switch that cannot
    /// be read stays off. Starts the server when it is on.
    private nonisolated static func makeScriptInterface(
        database: Database, pipeline: CapturePipeline,
        isException: @escaping @Sendable (String) -> Bool,
        onCopied: @escaping @Sendable (CopiedItem) -> Void
    ) -> ScriptInterfaceRunner {
        let settings = SettingsStore(database: database)
        let interfaceSwitch: ScriptInterfaceSwitch
        do {
            interfaceSwitch = try ScriptInterfaceSwitch(settings: settings)
        } catch {
            logger.error(
                "Script interface switch not read, it stays off: \(String(describing: error), privacy: .public)"
            )
            interfaceSwitch = ScriptInterfaceSwitch(isOn: false)
        }
        let handler = ScriptCommandHandler(
            database: database, search: SearchService(database: database),
            filters: { try CustomFilterStore(settings: settings).load().filters },
            pipeline: pipeline, clipboard: SystemScriptClipboard(), isException: isException,
            onCopied: onCopied)
        ScriptActions.shared.connect(handler: handler, interfaceSwitch: interfaceSwitch)
        let server = ScriptSocketServer(
            socketURL: scriptSocketURL(), handler: handler, isEnabled: { interfaceSwitch.isOn })
        let runner = ScriptInterfaceRunner(
            interfaceSwitch: interfaceSwitch, server: server, logger: logger)
        runner.apply()
        return runner
    }

    /// A sandbox run keeps its socket inside its own directory, never next to the real one.
    private nonisolated static func scriptSocketURL() -> URL {
        let root: URL
        if let sandbox = (try? Sandbox(environment: ProcessInfo.processInfo.environment)) ?? nil {
            root = sandbox.directory
        } else {
            root =
                (try? FileManager.default.url(
                    for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
                    create: true))
                ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        }
        return ScriptSocketPath.url(applicationSupport: root)
    }

    /// Locks the vault so the session key does not outlive the app; waits briefly for `bw`.
    private func lockBitwardenBeforeExit() {
        guard let bitwarden else { return }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await bitwarden.lock()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 3)
    }

    private func captureStarted(
        _ watcher: ClipboardWatcher, control: CaptureControl,
        snippetControl: SnippetCaptureControl, modules: ModuleSwitches, pasteControl: PasteControl,
        captureLimits: CaptureLimits, imageText: ImageTextIndexer, imageTextWorker: ImageTextWorker,
        clipboardRetention: ClipboardRetention, scriptInterface: ScriptInterfaceRunner,
        copyNotification: CopyNotificationControl, bitwarden: BitwardenSync,
        secrets: SecretParker, search: PaletteSearch,
        loadImage: @escaping (Int64) throws -> PasteboardImage?,
        loadFlavours: @escaping (Int64) throws -> [String: Data], suggestions: PasteSuggestions,
        shortcuts: ShortcutStore, lastFilter: LastFilterStore, quickPasteSource: QuickPasteSource,
        snippets: SnippetStore,
        templates: TemplateStore,
        snippetPromoter: SnippetPromoter,
        appearance: AppearanceStore
    ) {
        Theme.configure(store: appearance)
        self.watcher = watcher
        self.modules = modules
        self.scriptInterface = scriptInterface
        hotKeys.availability = { action in action.module.map(modules.isEnabled) ?? true }
        statusItemController?.attach(modules: modules)
        modules.observe { [weak self] in
            Task { @MainActor in self?.modulesChanged() }
        }
        self.bitwarden = bitwarden
        statusItemController?.attach(control: control)
        // One for everything that pastes, so that overlapping pastes restore the original.
        let pasteCoordinator = PasteCoordinator(writer: OwnCopyWriter(), system: SystemPaste())
        let palette = PaletteController(
            clipboard: search, snippets: SnippetPaletteSearch(store: snippets),
            templates: TemplatePaletteSearch(store: templates), queue: pasteQueue,
            deleteSnippet: { id in _ = try snippets.delete(id: id) },
            pasteControl: pasteControl,
            suggestions: suggestions, lastFilter: lastFilter,
            loadImage: loadImage, loadFlavours: loadFlavours, pasteCoordinator: pasteCoordinator)
        self.palette = palette
        statusItemController?.attach(palette: palette, hotKeys: hotKeys)
        hotKeys.load(store: shortcuts)
        hotKeys.bind(.openPalette) { [weak palette] in palette?.toggle(mode: .clipboard) }
        hotKeys.bind(.openSnippetPalette) { [weak palette] in palette?.toggle(mode: .snippets) }
        let queueController = PasteQueueController(
            queue: pasteQueue, pasteControl: pasteControl, coordinator: pasteCoordinator)
        self.queueController = queueController
        hotKeys.bind(.pasteNextQueued) { [weak queueController] in queueController?.pasteNext() }
        let quickPaste = QuickPasteController(
            source: quickPasteSource, lastFilter: lastFilter,
            customFilters: { [weak self] in self?.customFilters() ?? [] },
            pasteControl: pasteControl, loadImage: loadImage, loadFlavours: loadFlavours,
            coordinator: pasteCoordinator)
        self.quickPaste = quickPaste
        hotKeys.bind(.pastePreviousItem) { [weak quickPaste] in quickPaste?.pastePrevious() }
        hotKeys.bind(.pasteWithLastFilter) { [weak quickPaste] in quickPaste?.pasteWithLastFilter()
        }
        let shortcutsWindow = ShortcutsWindowController(registry: hotKeys)
        settingsServices = SettingsServices(
            capture: control, limits: captureLimits, retention: clipboardRetention,
            paste: pasteControl, snippetCapture: snippetControl, modules: modules,
            queue: pasteQueue,
            imageText: SettingsServices.ImageTextAccess(
                isEnabled: { imageText.control.isEnabled },
                setEnabled: { try imageText.setEnabled($0) }),
            scriptInterface: SettingsServices.ScriptInterfaceAccess(
                isOn: { scriptInterface.isOn },
                setOn: { try scriptInterface.setOn($0) },
                problem: { scriptInterface.problem }),
            copyNotification: copyNotification,
            notificationPermission: SettingsServices.NotificationPermissionAccess(
                current: { await SystemNotificationDelivery.permission() },
                request: { await SystemNotificationDelivery.requestPermission() }),
            appearance: SettingsServices.AppearanceAccess(
                current: { Theme.settings }, update: { try Theme.update($0) }),
            launchAtLogin: launchAtLogin, promoter: snippetPromoter, snippets: snippets,
            secrets: secrets,
            bitwarden: bitwarden, systemContext: systemContext,
            readsSafariKey: SafariContextSetting.key,
            onPauseChanged: { [weak self] in self?.statusItemController?.updateIcon() },
            onShowQueue: { [weak palette] in palette?.show(mode: .queue) },
            onShowPalette: { [weak palette] in palette?.show() },
            onShowShortcuts: { shortcutsWindow.show() },
            onShowFilterEditor: { [weak self] in self?.filterEditor?.show() },
            onImageTextEnabled: { imageTextWorker.startBackfill(after: .zero) })
    }

    /// Whether the palette may show `mode`: its module is on.
    private func isAvailable(_ mode: PaletteMode) -> Bool {
        switch mode {
        case .snippets: modules?.isEnabled(.snippets) ?? true
        case .templates: modules?.isEnabled(.templates) ?? true
        case .clipboard, .suggestions, .queue: true
        }
    }

    /// A module was switched on or off: the shortcuts and the sticky notes follow it.
    private func modulesChanged() {
        hotKeys.refreshAvailability()
        notes?.setActive(modules?.isEnabled(.notes) ?? true)
        if palette?.isVisible == true, let palette, !isAvailable(palette.mode) { palette.hide() }
        palette?.refreshSwitcher()
    }

    /// Opens the stored sticky notes and enables the menu items and the shortcut for new ones.
    private func notesAvailable(_ store: NoteStore) {
        let notes = NotesController(store: store)
        self.notes = notes
        notes.setActive(modules?.isEnabled(.notes) ?? true)
        notes.restore()
        hotKeys.bind(.newNote) { [weak notes] in notes?.newNote() }
        statusItemController?.attach(notes: notes)
    }

    /// Tells the main window that its areas can read and write.
    private func databaseOpened(
        _ database: Database, clipboard: ClipboardServices, importer: TextImporter,
        copyConfirmation: CopyConfirmation
    ) {
        let services = AppServices(
            database: database, clipboard: clipboard, importer: importer,
            settings: settingsServices, onCopied: { copyConfirmation.copied($0) })
        mainWindowCoordinator.services.markReady(services)
        notes?.attach(area: services.notes)
        let filters = CustomFilterStore(settings: SettingsStore(database: database))
        let load: () -> [CustomFilter] = { (try? filters.load().filters) ?? [] }
        palette?.isModeAvailable = { [weak self] mode in self?.isAvailable(mode) ?? true }
        palette?.customFilters = load
        customFilters = load
        let filterEditor = FilterEditorWindowController(store: filters)
        self.filterEditor = filterEditor
    }

    private func captureFailed(_ error: Error) {
        let message = CaptureProblem.menuText(for: error)
        statusItemController?.showCaptureProblem(
            message, detail: CaptureProblem.detailText(for: error))
        mainWindowCoordinator.services.markUnavailable(message)
    }
}
