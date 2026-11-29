import AppKit
import ClipKnotCore
import ClipKnotUI
import os

/// Owns the menu bar icon and its menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "menu")
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let mainWindow: MainWindowCoordinator
    private let openMainWindowItem = NSMenuItem()
    private let launchAtLogin: LaunchAtLoginController
    private let launchAtLoginItem = NSMenuItem()
    private let appearanceItem = NSMenuItem()
    private var appearanceWindow: AppearanceWindowController?
    private let errorItem = NSMenuItem()
    private let captureItem = NSMenuItem()
    private let pasteboardAccess: any PasteboardAccessProvider
    private let pasteboardItem = NSMenuItem()
    private let systemContext: SystemContext
    private let accessibilityItem = NSMenuItem()
    private let automationItem = NSMenuItem()
    private let safariItem = NSMenuItem()
    private let pauseItem = NSMenuItem()
    private let snippetCaptureItem = NSMenuItem()
    private var snippetControl: SnippetCaptureControl?
    private let restoreClipboardItem = NSMenuItem()
    private let suggestNextPasteItem = NSMenuItem()
    private let recogniseImageTextItem = NSMenuItem()
    private var pasteControl: PasteControl?
    private var imageText: ImageTextIndexer?
    /// Called after the user switched recognition on, so the stored images are recognised.
    var onImageTextEnabled: (() -> Void)?
    private let queueItem = NSMenuItem()
    private let sequenceModeItem = NSMenuItem()
    private let pasteNextItem = NSMenuItem()
    private let showQueueItem = NSMenuItem()
    private let clearQueueItem = NSMenuItem()
    private var queueController: PasteQueueController?
    private let snippetBackfillItem = NSMenuItem()
    private var snippetPromoter: SnippetPromoter?
    private var isBackfillingSnippets = false
    private let ignoreAppItem = NSMenuItem()
    private let ignoredAppsItem = NSMenuItem()
    private let captureLimitsItem = NSMenuItem()
    private let retentionItem = NSMenuItem()
    private var historyRetention: HistoryRetention?
    private var captureLimits: CaptureLimits?
    private static let minimumLengthPresets = [1, 2, 5, 10]
    private static let maximumLengthPresets = [10_000, 100_000, 1_000_000]
    private static let maximumImageMegabytePresets = [1, 5, 10, 50]
    private let bitwardenItem = NSMenuItem()
    private let bitwardenStatusItem = NSMenuItem()
    private let bitwardenUnlockItem = NSMenuItem()
    private let bitwardenTransferItem = NSMenuItem()
    private let bitwardenLockItem = NSMenuItem()
    private let bitwardenMessageItem = NSMenuItem()
    private let bitwardenInstallItem = NSMenuItem()
    private let progressHUD = ProgressHUD()
    private var bitwardenIsUnlocked = false
    private var bitwardenCanUnlock = false
    private var bitwardenWork: BitwardenWork? {
        didSet { applyBitwardenAvailability() }
    }
    private let bitwardenInstaller: any BitwardenInstalling = HomebrewBitwardenInstaller()
    private let paletteItem = NSMenuItem()
    private var palette: PaletteController?
    private let snippetPaletteItem = NSMenuItem()
    private let pastePreviousItem = NSMenuItem()
    private let pasteWithLastFilterItem = NSMenuItem()
    private let shortcutsItem = NSMenuItem()
    private var hotKeys: HotKeyRegistry?
    private var quickPaste: QuickPasteController?
    private var shortcutsWindow: ShortcutsWindowController?
    private let snippetExplorerItem = NSMenuItem()
    private let newNoteItem = NSMenuItem()
    private let showNotesItem = NSMenuItem()
    private var notes: NotesController?
    private let templateManagerItem = NSMenuItem()
    private let templatePaletteItem = NSMenuItem()
    private let filterEditorItem = NSMenuItem()
    private var filterEditor: FilterEditorWindowController?
    private let historyItem = NSMenuItem()
    private let pasteboardsItem = NSMenuItem()
    private let importItem = NSMenuItem()
    private let removeImportItem = NSMenuItem()
    private let exceptionsItem = NSMenuItem()
    private var secrets: SecretParker?
    private var control: CaptureControl?
    /// Whether the accessibility dialog was shown since this launch; kept in memory only, so a
    /// reset of the permission is handled by the next launch.
    private var hasAskedForAccessibility = false
    private var bitwarden: BitwardenSync?
    private var fatalProblem: String?
    private var fatalProblemDetail: String?

    init(
        launchAtLogin: LaunchAtLoginController, systemContext: SystemContext,
        mainWindow: MainWindowCoordinator,
        pasteboardAccess: any PasteboardAccessProvider = SystemPasteboardAccessProvider()
    ) {
        self.mainWindow = mainWindow
        self.launchAtLogin = launchAtLogin
        self.systemContext = systemContext
        self.pasteboardAccess = pasteboardAccess
        super.init()
        updateIcon()
        statusItem.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        openMainWindowItem.title = "ClipKnot öffnen"
        openMainWindowItem.target = self
        openMainWindowItem.action = #selector(openMainWindow)
        menu.addItem(openMainWindowItem)
        menu.addItem(.separator())

        paletteItem.title = "Suchpalette öffnen"
        paletteItem.target = self
        paletteItem.action = #selector(openPalette)
        paletteItem.isEnabled = false
        menu.addItem(paletteItem)

        pastePreviousItem.title = "Vorheriges Element einfügen"
        pastePreviousItem.target = self
        pastePreviousItem.action = #selector(pastePrevious)
        pastePreviousItem.isEnabled = false
        pastePreviousItem.image = Symbols.image("arrow.uturn.backward", nil)
        menu.addItem(pastePreviousItem)

        pasteWithLastFilterItem.title = "Aktuellen Eintrag mit letztem Filter einfügen"
        pasteWithLastFilterItem.target = self
        pasteWithLastFilterItem.action = #selector(pasteWithLastFilter)
        pasteWithLastFilterItem.isEnabled = false
        pasteWithLastFilterItem.image = Symbols.image("line.3.horizontal.decrease", nil)
        menu.addItem(pasteWithLastFilterItem)

        historyItem.title = "Verlauf öffnen …"
        historyItem.target = self
        historyItem.action = #selector(openHistory)
        historyItem.isEnabled = false
        menu.addItem(historyItem)

        pasteboardsItem.title = "Pasteboards verwalten …"
        pasteboardsItem.target = self
        pasteboardsItem.action = #selector(openPasteboards)
        menu.addItem(pasteboardsItem)
        restoreClipboardItem.title = "Zwischenablage nach dem Einfügen wiederherstellen"
        restoreClipboardItem.target = self
        restoreClipboardItem.action = #selector(toggleRestoreClipboard)
        restoreClipboardItem.isEnabled = false
        menu.addItem(restoreClipboardItem)
        suggestNextPasteItem.title = "Nächste Einfügung vorschlagen"
        suggestNextPasteItem.target = self
        suggestNextPasteItem.action = #selector(toggleSuggestNextPaste)
        suggestNextPasteItem.isEnabled = false
        menu.addItem(suggestNextPasteItem)
        recogniseImageTextItem.title = "Text in Bildern erkennen"
        recogniseImageTextItem.target = self
        recogniseImageTextItem.action = #selector(toggleRecogniseImageText)
        recogniseImageTextItem.isEnabled = false
        menu.addItem(recogniseImageTextItem)
        makeQueueMenu()
        menu.addItem(queueItem)
        // The clipboard history and the snippet collection are separate features.
        menu.addItem(.separator())

        snippetPaletteItem.title = "Snippet-Suche öffnen"
        snippetPaletteItem.target = self
        snippetPaletteItem.action = #selector(openSnippetPalette)
        snippetPaletteItem.isEnabled = false
        menu.addItem(snippetPaletteItem)

        snippetExplorerItem.title = "Snippets öffnen …"
        snippetExplorerItem.target = self
        snippetExplorerItem.action = #selector(openSnippetExplorer)
        menu.addItem(snippetExplorerItem)

        templatePaletteItem.title = "Template-Suche öffnen"
        templatePaletteItem.target = self
        templatePaletteItem.action = #selector(openTemplatePalette)
        templatePaletteItem.isEnabled = false
        menu.addItem(templatePaletteItem)

        templateManagerItem.title = "Templates verwalten …"
        templateManagerItem.target = self
        templateManagerItem.action = #selector(openTemplateManager)
        menu.addItem(templateManagerItem)

        filterEditorItem.title = "Filter verwalten …"
        filterEditorItem.target = self
        filterEditorItem.action = #selector(openFilterEditor)
        filterEditorItem.isEnabled = false
        menu.addItem(filterEditorItem)
        snippetCaptureItem.title = "Snippets automatisch erfassen"
        snippetCaptureItem.target = self
        snippetCaptureItem.action = #selector(toggleSnippetCapture)
        snippetCaptureItem.isEnabled = false
        menu.addItem(snippetCaptureItem)
        snippetBackfillItem.title = "Snippets aus Verlauf übernehmen …"
        snippetBackfillItem.target = self
        snippetBackfillItem.action = #selector(backfillSnippets)
        snippetBackfillItem.isEnabled = false
        menu.addItem(snippetBackfillItem)
        menu.addItem(.separator())

        newNoteItem.title = "Neue Notiz"
        newNoteItem.target = self
        newNoteItem.action = #selector(createNote)
        newNoteItem.isEnabled = false
        newNoteItem.image = Symbols.image("note.text.badge.plus", nil)
        menu.addItem(newNoteItem)
        showNotesItem.title = "Alle Notizen anzeigen"
        showNotesItem.target = self
        showNotesItem.action = #selector(showAllNotes)
        showNotesItem.isEnabled = false
        showNotesItem.image = Symbols.image("note.text", nil)
        menu.addItem(showNotesItem)
        menu.addItem(.separator())

        importItem.title = "Textdatei importieren …"
        importItem.target = self
        importItem.action = #selector(openImport)
        importItem.isEnabled = false
        menu.addItem(importItem)
        removeImportItem.title = "Import löschen …"
        removeImportItem.target = self
        removeImportItem.action = #selector(openImportRemoval)
        removeImportItem.isEnabled = false
        menu.addItem(removeImportItem)
        pauseItem.target = self
        pauseItem.action = #selector(togglePause)
        pauseItem.isEnabled = false
        menu.addItem(pauseItem)
        ignoreAppItem.target = self
        ignoreAppItem.action = #selector(ignoreFrontmostApp)
        ignoreAppItem.isEnabled = false
        menu.addItem(ignoreAppItem)
        ignoredAppsItem.title = "Ignorieren"
        ignoredAppsItem.submenu = NSMenu()
        ignoredAppsItem.isHidden = true
        menu.addItem(ignoredAppsItem)
        captureLimitsItem.title = "Erfassung"
        captureLimitsItem.submenu = NSMenu()
        captureLimitsItem.isEnabled = false
        menu.addItem(captureLimitsItem)
        retentionItem.title = "Aufbewahrung"
        retentionItem.submenu = NSMenu()
        retentionItem.isEnabled = false
        menu.addItem(retentionItem)
        menu.addItem(.separator())

        paletteItem.image = Symbols.image("magnifyingglass", nil)
        snippetPaletteItem.image = Symbols.image("text.magnifyingglass", nil)
        historyItem.image = Symbols.image("clock", nil)
        pasteboardsItem.image = Symbols.image("rectangle.stack", nil)
        snippetExplorerItem.image = Symbols.image("curlybraces", nil)
        templateManagerItem.image = Symbols.image("doc.text", nil)
        filterEditorItem.image = Symbols.image("wand.and.stars", nil)
        importItem.image = Symbols.image("square.and.arrow.down", nil)
        removeImportItem.image = Symbols.image("trash", nil)
        ignoreAppItem.image = Symbols.image("nosign", nil)

        appearanceItem.title = "Erscheinungsbild …"
        appearanceItem.image = Symbols.image("paintbrush", nil)
        appearanceItem.target = self
        appearanceItem.action = #selector(openAppearance)
        appearanceItem.isEnabled = false
        menu.addItem(appearanceItem)

        shortcutsItem.title = "Kurzbefehle …"
        shortcutsItem.image = Symbols.image("keyboard", nil)
        shortcutsItem.target = self
        shortcutsItem.action = #selector(openShortcuts)
        shortcutsItem.isEnabled = false
        menu.addItem(shortcutsItem)

        launchAtLoginItem.title = "Beim Anmelden starten"
        launchAtLoginItem.target = self
        launchAtLoginItem.action = #selector(toggleLaunchAtLogin)
        menu.addItem(launchAtLoginItem)

        errorItem.isEnabled = false
        errorItem.isHidden = true
        menu.addItem(errorItem)

        captureItem.target = self
        captureItem.action = #selector(showCaptureProblemDetail)
        captureItem.isEnabled = false
        captureItem.isHidden = true
        menu.addItem(captureItem)

        pasteboardItem.target = self
        pasteboardItem.action = #selector(openPasteboardSettings)
        pasteboardItem.isHidden = true
        menu.addItem(pasteboardItem)

        menu.addItem(.separator())
        accessibilityItem.target = self
        accessibilityItem.action = #selector(openAccessibilitySettings)
        menu.addItem(accessibilityItem)
        automationItem.target = self
        automationItem.action = #selector(openAutomationSettings)
        menu.addItem(automationItem)
        safariItem.title = "Safari-Kontext lesen (private Fenster nicht erkennbar)"
        safariItem.target = self
        safariItem.action = #selector(toggleSafari)
        menu.addItem(safariItem)

        menu.addItem(.separator())
        exceptionsItem.title = "Secret-Ausnahmen"
        exceptionsItem.submenu = NSMenu()
        exceptionsItem.isHidden = true
        menu.addItem(exceptionsItem)
        bitwardenItem.title = "Bitwarden"
        bitwardenItem.submenu = makeBitwardenMenu()
        bitwardenItem.isHidden = true
        menu.addItem(bitwardenItem)

        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: "ClipKnot beenden", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        quit.image = Symbols.image("xmark.circle", nil)
        menu.addItem(quit)
        return menu
    }

    private func makeBitwardenMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        bitwardenStatusItem.isEnabled = false
        menu.addItem(bitwardenStatusItem)
        bitwardenMessageItem.isEnabled = false
        bitwardenMessageItem.isHidden = true
        menu.addItem(bitwardenMessageItem)
        menu.addItem(.separator())
        bitwardenInstallItem.title = "Bitwarden-CLI installieren …"
        bitwardenInstallItem.target = self
        bitwardenInstallItem.action = #selector(installBitwardenCLI)
        bitwardenInstallItem.isHidden = true
        menu.addItem(bitwardenInstallItem)
        bitwardenUnlockItem.title = "Entsperren und Secrets übertragen …"
        bitwardenUnlockItem.target = self
        bitwardenUnlockItem.action = #selector(unlockBitwarden)
        menu.addItem(bitwardenUnlockItem)
        bitwardenTransferItem.title = "Geparkte Secrets jetzt übertragen"
        bitwardenTransferItem.target = self
        bitwardenTransferItem.action = #selector(transferToBitwarden)
        menu.addItem(bitwardenTransferItem)
        bitwardenLockItem.title = "Sperren"
        bitwardenLockItem.target = self
        bitwardenLockItem.action = #selector(lockBitwarden)
        menu.addItem(bitwardenLockItem)
        return menu
    }

    private func makeQueueMenu() {
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        sequenceModeItem.title = "Sequenz-Modus (neue Kopien anhängen)"
        sequenceModeItem.target = self
        sequenceModeItem.action = #selector(toggleSequenceMode)
        pasteNextItem.title = "Nächsten Eintrag einfügen"
        pasteNextItem.target = self
        pasteNextItem.action = #selector(pasteNextQueued)
        showQueueItem.title = "Warteschlange anzeigen …"
        showQueueItem.target = self
        showQueueItem.action = #selector(showQueue)
        clearQueueItem.title = "Warteschlange leeren"
        clearQueueItem.target = self
        clearQueueItem.action = #selector(clearQueue)
        for item in [sequenceModeItem, pasteNextItem, showQueueItem, clearQueueItem] {
            item.isEnabled = false
            submenu.addItem(item)
        }
        queueItem.title = "Warteschlange"
        queueItem.submenu = submenu
        queueItem.isEnabled = false
    }

    /// Shows the number of queued entries in the title and enables what applies right now.
    private func refreshQueue() {
        guard let queue = queueController?.queue else { return }
        let count = queue.count
        queueItem.title = count == 0 ? "Warteschlange" : "Warteschlange (\(count))"
        sequenceModeItem.state = queue.isSequenceMode ? .on : .off
        pasteNextItem.isEnabled = count > 0
        showQueueItem.isEnabled = palette != nil
        clearQueueItem.isEnabled = count > 0
    }

    /// Enables the queue items once the palette and its shortcut exist.
    func attach(queueController: PasteQueueController) {
        self.queueController = queueController
        queueItem.isEnabled = true
        sequenceModeItem.isEnabled = true
        refreshQueue()
    }

    @objc private func toggleSequenceMode() {
        guard let queue = queueController?.queue else { return }
        queue.setSequenceMode(!queue.isSequenceMode)
    }

    @objc private func pasteNextQueued() {
        // The menu is still closing; the app that was in front gets the paste afterwards.
        DispatchQueue.main.async { [queueController] in queueController?.pasteNext() }
    }

    @objc private func showQueue() {
        DispatchQueue.main.async { [palette] in palette?.show(mode: .queue) }
    }

    @objc private func clearQueue() {
        queueController?.clear()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshShortcutTitles()
        refreshQueue()
        refreshBitwarden()
        refreshExceptions()
        launchAtLoginItem.state = launchAtLogin.isEnabled ? .on : .off
        let paused = control?.isPaused ?? false
        pauseItem.title = paused ? "Aufzeichnung fortsetzen" : "Aufzeichnung pausieren"
        pauseItem.image = Symbols.image(paused ? "play" : "pause", nil)
        snippetCaptureItem.state = (snippetControl?.isEnabled ?? false) ? .on : .off
        restoreClipboardItem.state = (pasteControl?.restoresClipboard ?? false) ? .on : .off
        suggestNextPasteItem.state = (pasteControl?.suggestsNextPaste ?? false) ? .on : .off
        recogniseImageTextItem.state = (imageText?.control.isEnabled ?? false) ? .on : .off
        let front = Self.frontmostForeignApp()
        ignoreAppItem.title = front.map { "„\($0.name)“ ignorieren" } ?? "Frontmost-App ignorieren"
        ignoreAppItem.isEnabled = control != nil && front != nil
        captureItem.title = fatalProblem ?? ""
        captureItem.isEnabled = fatalProblemDetail != nil
        captureItem.isHidden = fatalProblem == nil
        refreshPasteboardAccess()
        refreshIgnoredApps()
        refreshCaptureLimits()
        refreshRetention()
        updateIcon()
        let status = systemContext.permissionStatus
        accessibilityItem.title =
            status.accessibilityGranted
            ? "Fenstertitel: erlaubt" : "Fenstertitel: Bedienungshilfen erlauben …"
        accessibilityItem.state = status.accessibilityGranted ? .on : .off
        accessibilityItem.isEnabled = !status.accessibilityGranted
        automationItem.title = Self.automationTitle(status.automation)
        safariItem.state = Self.readsSafari ? .on : .off
        errorItem.title = launchAtLogin.errorMessage ?? ""
        errorItem.isHidden = launchAtLogin.errorMessage == nil
    }

    /// Warns when macOS asks before each clipboard read or forbids it, since capture then sees nothing.
    private func refreshPasteboardAccess() {
        let hint = pasteboardAccess.current().hint
        pasteboardItem.title = hint ?? ""
        pasteboardItem.isHidden = hint == nil
    }

    @objc private func openPasteboardSettings() {
        openSettings("Privacy_Pasteboard")
    }

    /// Enables the pause and ignore items once the database is open.
    func attach(control: CaptureControl) {
        self.control = control
        pauseItem.isEnabled = true
        updateIcon()
    }

    /// Enables the snippet collection toggle once the database is open.
    func attach(snippetControl: SnippetCaptureControl) {
        self.snippetControl = snippetControl
        snippetCaptureItem.isEnabled = true
    }

    /// Enables the "restore clipboard after pasting" toggle once the database is open.
    func attach(pasteControl: PasteControl) {
        self.pasteControl = pasteControl
        restoreClipboardItem.isEnabled = true
        suggestNextPasteItem.isEnabled = true
    }

    /// Enables the image text item once the database is open.
    func attach(imageText: ImageTextIndexer) {
        self.imageText = imageText
        recogniseImageTextItem.isEnabled = true
    }

    /// Enables the capture limit items once the database is open.
    func attach(captureLimits: CaptureLimits) {
        self.captureLimits = captureLimits
        captureLimitsItem.isEnabled = true
    }

    /// Rebuilds the "Erfassung" submenu so it shows the current choices.
    private func refreshCaptureLimits() {
        guard let captureLimits else { return }
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        let trim = NSMenuItem(
            title: "Leerraum am Rand trimmen", action: #selector(toggleTrimWhitespace),
            keyEquivalent: "")
        trim.target = self
        trim.state = captureLimits.trimsWhitespace ? .on : .off
        submenu.addItem(trim)
        submenu.addItem(.separator())
        submenu.addItem(
            lengthMenuItem(
                title: "Mindestlänge", presets: Self.minimumLengthPresets,
                current: captureLimits.minimumLength, action: #selector(chooseMinimumLength(_:))))
        submenu.addItem(
            lengthMenuItem(
                title: "Maximallänge", presets: Self.maximumLengthPresets,
                current: captureLimits.maximumLength, action: #selector(chooseMaximumLength(_:))))
        submenu.addItem(imageSizeMenuItem(current: captureLimits.maximumImageBytes))
        captureLimitsItem.submenu = submenu
    }

    private func imageSizeMenuItem(current: Int) -> NSMenuItem {
        let parent = NSMenuItem(title: "Maximale Bildgrösse", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for megabytes in Self.maximumImageMegabytePresets {
            let bytes = megabytes * 1_000_000
            let item = NSMenuItem(
                title: "\(megabytes) MB", action: #selector(chooseMaximumImageSize(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = bytes
            item.state = bytes == current ? .on : .off
            submenu.addItem(item)
        }
        parent.submenu = submenu
        return parent
    }

    @objc private func chooseMaximumImageSize(_ sender: NSMenuItem) {
        guard let captureLimits, let value = sender.representedObject as? Int else { return }
        do {
            try captureLimits.setMaximumImageBytes(value)
        } catch {
            showSaveProblem()
        }
    }

    /// Enables the retention menu once the database is open.
    func attach(historyRetention: HistoryRetention) {
        self.historyRetention = historyRetention
        retentionItem.isEnabled = true
    }

    private static let retentionTitles: [(RetentionPeriod, String)] = [
        (.forever, "Für immer"), (.days30, "30 Tage"), (.days90, "90 Tage"),
        (.days365, "365 Tage"),
    ]

    /// Rebuilds the "Aufbewahrung" submenu so it shows the current choice.
    private func refreshRetention() {
        guard let historyRetention else { return }
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for (period, title) in Self.retentionTitles {
            let item = NSMenuItem(
                title: title, action: #selector(chooseRetention(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = period.rawValue
            item.state = period == historyRetention.period ? .on : .off
            submenu.addItem(item)
        }
        retentionItem.submenu = submenu
    }

    /// Saves the period; a period that would delete entries is confirmed with their number first.
    @objc private func chooseRetention(_ sender: NSMenuItem) {
        guard let historyRetention,
            let period = (sender.representedObject as? String).flatMap(RetentionPeriod.init)
        else { return }
        do {
            switch try historyRetention.choose(period) {
            case .applied:
                return
            case .needsConfirmation(let affected):
                let title = Self.retentionTitles.first { $0.0 == period }?.1 ?? period.rawValue
                let alert = NSAlert()
                alert.messageText = "Verlauf nach \(title) bereinigen?"
                alert.informativeText =
                    "\(affected) Einträge, die älter sind und weder favorisiert noch angeheftet sind, werden beim nächsten Wartungslauf unwiderruflich gelöscht. Snippets bleiben erhalten. Diese Rückfrage kommt für diese Frist nur einmal."
                alert.alertStyle = .warning
                alert.addButton(withTitle: "Bereinigen")
                alert.addButton(withTitle: "Abbrechen")
                NSApp.activate(ignoringOtherApps: true)
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                try historyRetention.confirm(period)
            }
        } catch {
            showSaveProblem()
        }
    }

    private func lengthMenuItem(title: String, presets: [Int], current: Int, action: Selector)
        -> NSMenuItem
    {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for value in presets {
            let item = NSMenuItem(
                title: "\(value.formatted()) Zeichen", action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = value == current ? .on : .off
            submenu.addItem(item)
        }
        parent.submenu = submenu
        return parent
    }

    @objc private func toggleTrimWhitespace() {
        guard let captureLimits else { return }
        do {
            try captureLimits.setTrimsWhitespace(!captureLimits.trimsWhitespace)
        } catch {
            showSaveProblem()
        }
    }

    @objc private func chooseMinimumLength(_ sender: NSMenuItem) {
        guard let captureLimits, let value = sender.representedObject as? Int else { return }
        do {
            try captureLimits.setMinimumLength(value)
        } catch {
            showSaveProblem()
        }
    }

    @objc private func chooseMaximumLength(_ sender: NSMenuItem) {
        guard let captureLimits, let value = sender.representedObject as? Int else { return }
        do {
            try captureLimits.setMaximumLength(value)
        } catch {
            showSaveProblem()
        }
    }

    @objc private func toggleRestoreClipboard() {
        guard let pasteControl else { return }
        do {
            try pasteControl.setRestoresClipboard(!pasteControl.restoresClipboard)
        } catch {
            showSaveProblem()
        }
    }

    @objc private func toggleSuggestNextPaste() {
        guard let pasteControl else { return }
        do {
            try pasteControl.setSuggestsNextPaste(!pasteControl.suggestsNextPaste)
        } catch {
            showSaveProblem()
        }
    }

    @objc private func toggleRecogniseImageText() {
        guard let imageText else { return }
        let enable = !imageText.control.isEnabled
        do {
            try imageText.setEnabled(enable)
            if enable { onImageTextEnabled?() }
        } catch {
            showSaveProblem()
        }
    }

    @objc private func toggleSnippetCapture() {
        guard let snippetControl else { return }
        do {
            try snippetControl.setEnabled(!snippetControl.isEnabled)
        } catch {
            showSaveProblem()
        }
    }

    /// Enables seeding the snippet collection from the history once the database is open.
    func attach(snippetPromoter: SnippetPromoter) {
        self.snippetPromoter = snippetPromoter
        snippetBackfillItem.isEnabled = true
    }

    /// Asks first, then reads the whole history off the main thread and reports counts only.
    @objc private func backfillSnippets() {
        guard let snippetPromoter, !isBackfillingSnippets else { return }
        let alert = NSAlert()
        alert.messageText = "Snippets aus Verlauf übernehmen?"
        alert.informativeText =
            "ClipKnot durchsucht den Verlauf nach Shell-, SQL- und YAML-Befehlen und übernimmt sie anonymisiert als Snippets. Gelöschte Snippets kommen nicht zurück, der Verlauf bleibt unverändert."
        alert.addButton(withTitle: "Übernehmen")
        alert.addButton(withTitle: "Abbrechen")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        isBackfillingSnippets = true
        snippetBackfillItem.isEnabled = false
        snippetBackfillItem.title = "Snippets werden übernommen …"
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Result { try snippetPromoter.backfill() }
            await self?.finishSnippetBackfill(result)
        }
    }

    private func finishSnippetBackfill(_ result: Result<BackfillReport, Error>) {
        isBackfillingSnippets = false
        snippetBackfillItem.isEnabled = true
        snippetBackfillItem.title = "Snippets aus Verlauf übernehmen …"
        let alert = NSAlert()
        switch result {
        case .success(let report):
            alert.messageText = "Snippets übernommen"
            alert.informativeText =
                "\(report.examined) Einträge geprüft, \(report.added) neue Snippets übernommen."
        case .failure(let error):
            Self.logger.error(
                "Snippet backfill failed: \(String(describing: error), privacy: .public)")
            alert.messageText = "Übernahme fehlgeschlagen"
            alert.informativeText =
                "Das Übernehmen ist fehlgeschlagen. Bereits übernommene Einträge bleiben erhalten; ein erneuter Lauf setzt sie fort."
        }
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    func attach(palette: PaletteController) {
        self.palette = palette
        paletteItem.isEnabled = true
        snippetPaletteItem.isEnabled = true
        templatePaletteItem.isEnabled = true
    }

    func attach(notes: NotesController) {
        self.notes = notes
        newNoteItem.isEnabled = true
        showNotesItem.isEnabled = true
    }

    @objc private func createNote() {
        DispatchQueue.main.async { [notes] in notes?.newNote() }
    }

    @objc private func showAllNotes() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.notes) }
    }

    @objc private func openPasteboards() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.pasteboards) }
    }

    @objc private func openTemplateManager() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.templates) }
    }

    func attach(filterEditor: FilterEditorWindowController) {
        self.filterEditor = filterEditor
        filterEditorItem.isEnabled = true
    }

    @objc private func openFilterEditor() {
        DispatchQueue.main.async { [filterEditor] in filterEditor?.show() }
    }

    @objc private func openTemplatePalette() {
        DispatchQueue.main.async { [palette] in palette?.show(mode: .templates) }
    }

    @objc private func openSnippetPalette() {
        // The menu is still closing; the panel opens right after.
        DispatchQueue.main.async { [palette] in palette?.show(mode: .snippets) }
    }

    @objc private func openSnippetExplorer() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.snippets) }
    }

    /// Enables the appearance settings once the look is loaded from the database, so a change is
    /// saved.
    func attach(appearance: AppearanceWindowController) {
        appearanceWindow = appearance
        appearanceItem.isEnabled = true
    }

    /// Enables the shortcut settings and the two quick-paste items.
    func attach(
        hotKeys: HotKeyRegistry, shortcutsWindow: ShortcutsWindowController,
        quickPaste: QuickPasteController
    ) {
        self.hotKeys = hotKeys
        self.shortcutsWindow = shortcutsWindow
        self.quickPaste = quickPaste
        shortcutsItem.isEnabled = true
        pastePreviousItem.isEnabled = true
        pasteWithLastFilterItem.isEnabled = true
    }

    /// Each item shows its current combination, or says another app holds it.
    private func refreshShortcutTitles() {
        guard let hotKeys else { return }
        let titles: [(NSMenuItem, ShortcutAction)] = [
            (paletteItem, .openPalette), (snippetPaletteItem, .openSnippetPalette),
            (pasteNextItem, .pasteNextQueued), (newNoteItem, .newNote),
            (pastePreviousItem, .pastePreviousItem),
            (pasteWithLastFilterItem, .pasteWithLastFilter),
        ]
        for (item, action) in titles {
            item.title = hotKeys.menuTitle(
                Self.shortcutBaseTitles[action] ?? action.title, for: action)
        }
    }

    private static let shortcutBaseTitles: [ShortcutAction: String] = [
        .pasteNextQueued: "Nächsten Eintrag einfügen"
    ]

    @objc private func pastePrevious() {
        // The menu is still closing; the app that was in front gets the paste afterwards.
        DispatchQueue.main.async { [quickPaste] in quickPaste?.pastePrevious() }
    }

    @objc private func pasteWithLastFilter() {
        DispatchQueue.main.async { [quickPaste] in quickPaste?.pasteWithLastFilter() }
    }

    @objc private func openShortcuts() {
        DispatchQueue.main.async { [shortcutsWindow] in shortcutsWindow?.show() }
    }

    @objc private func openAppearance() {
        DispatchQueue.main.async { [appearanceWindow] in appearanceWindow?.show() }
    }

    /// Opens the main window on the area it showed last.
    @objc private func openMainWindow() {
        mainWindow.show(mainWindow.state.selectedArea)
    }

    /// The areas that read the database can be opened once it is open.
    func enableDatabaseAreas() {
        historyItem.isEnabled = true
        importItem.isEnabled = true
        removeImportItem.isEnabled = true
    }

    @objc private func openImport() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.importer) }
    }

    @objc private func openImportRemoval() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.importer) }
    }

    @objc private func openHistory() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.history) }
    }

    @objc private func openPalette() {
        // The menu is still closing; the panel opens right after.
        DispatchQueue.main.async { [palette] in palette?.show() }
    }

    func attach(secrets: SecretParker) {
        self.secrets = secrets
        exceptionsItem.isHidden = false
    }

    private func refreshExceptions() {
        guard let secrets else { return }
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        let exceptions = (try? secrets.exceptions()) ?? []
        for exception in exceptions {
            let item = NSMenuItem(
                title: "\(exception.label) – Ausnahme entfernen (Verlaufseintrag bleibt)",
                action: #selector(removeSecretException(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = exception.id
            submenu.addItem(item)
        }
        if exceptions.isEmpty {
            let none = NSMenuItem(title: "Keine Ausnahmen", action: nil, keyEquivalent: "")
            none.isEnabled = false
            submenu.addItem(none)
        }
        exceptionsItem.submenu = submenu
    }

    @objc private func removeSecretException(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? Int64 else { return }
        do {
            try secrets?.removeException(id: id)
        } catch {
            showSaveProblem()
        }
    }

    /// Enables the Bitwarden menu once the database is open.
    func attach(bitwarden: BitwardenSync) {
        self.bitwarden = bitwarden
        bitwardenItem.isHidden = false
    }

    private func refreshBitwarden() {
        guard let bitwarden else { return }
        Task { [weak self] in
            let result = await bitwarden.status()
            self?.showBitwardenStatus(result)
        }
    }

    private func showBitwardenStatus(_ result: Result<BitwardenStatus, BitwardenError>) {
        var unlocked = false
        var canUnlock = false
        var canInstall = false
        switch result {
        case .success(.unlocked):
            bitwardenStatusItem.title = "Bitwarden: entsperrt"
            unlocked = true
        case .success(.locked):
            bitwardenStatusItem.title =
                "Bitwarden: gesperrt – geparkte Secrets warten im Schlüsselbund"
            canUnlock = true
        case .success(.loggedOut):
            bitwardenStatusItem.title = "Bitwarden: nicht angemeldet (im Terminal „bw login“)"
        case .failure(let error):
            bitwardenStatusItem.title = "Bitwarden: " + Self.describe(error)
            canUnlock = error != .notInstalled && error != .loggedOut
            // Only offered when Homebrew can do it; otherwise the status stays as it is.
            canInstall = error == .notInstalled && bitwardenInstaller.isAvailable
        }
        bitwardenInstallItem.isHidden = !canInstall
        bitwardenInstallItem.isEnabled = canInstall
        bitwardenIsUnlocked = unlocked
        bitwardenCanUnlock = canUnlock
        applyBitwardenAvailability()
    }

    /// Enables the items for the current status and shows a spinner while work is running, so a
    /// click is never met with silence.
    private func applyBitwardenAvailability() {
        let availability = BitwardenMenuAvailability(
            unlocked: bitwardenIsUnlocked, canUnlock: bitwardenCanUnlock, work: bitwardenWork)
        bitwardenUnlockItem.isEnabled = availability.unlockEnabled
        bitwardenTransferItem.isEnabled = availability.transferEnabled
        bitwardenLockItem.isEnabled = availability.lockEnabled
        if let text = availability.progressText {
            bitwardenMessageItem.view = Self.progressView(text: text)
            bitwardenMessageItem.isHidden = false
            progressHUD.show(text)
        } else {
            bitwardenMessageItem.view = nil
            progressHUD.hide()
        }
        updateIcon()
    }

    private static func progressView(text: String) -> NSView {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.startAnimation(nil)
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [spinner, label])
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 4, right: 14)
        stack.frame.size = stack.fittingSize
        return stack
    }

    private static func describe(_ error: BitwardenError) -> String {
        switch error {
        case .notInstalled:
            "Bitwarden-CLI („bw“) nicht installiert – geparkte Secrets bleiben im Schlüsselbund"
        case .loggedOut: "nicht angemeldet (im Terminal „bw login“)"
        case .locked: "gesperrt"
        case .invalidMasterPassword: "Masterpasswort falsch"
        case .offline: "keine Verbindung – geparkte Secrets bleiben im Schlüsselbund"
        case .timedOut: "keine Antwort – geparkte Secrets bleiben im Schlüsselbund"
        case .busy: "Übertragung läuft bereits"
        case .unexpectedOutput, .commandFailed:
            "nicht erreichbar – geparkte Secrets bleiben im Schlüsselbund"
        }
    }

    private func showTransfer(_ report: TransferReport) {
        var parts: [String] = []
        if report.transferred > 0 { parts.append("\(report.transferred) Secret(s) übertragen") }
        if let failure = report.failure {
            parts.append("\(report.remaining) warten noch: " + Self.describe(failure))
        } else if report.transferred == 0 {
            parts.append("Keine Secrets zu übertragen")
        }
        bitwardenMessageItem.title = parts.joined(separator: " · ")
        bitwardenMessageItem.isHidden = false
    }

    @objc private func unlockBitwarden() {
        guard let bitwarden else { return }
        let alert = NSAlert()
        alert.messageText = "Bitwarden entsperren"
        alert.informativeText =
            "Das Masterpasswort wird nur an Bitwarden übergeben und nicht gespeichert."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Entsperren")
        alert.addButton(withTitle: "Abbrechen")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else {
            return
        }
        let password = field.stringValue
        field.stringValue = ""
        bitwardenWork = .unlocking
        Task { [weak self] in
            defer { self?.finishBitwardenWork() }
            do {
                let report = try await bitwarden.unlock(masterPassword: password)
                self?.showTransfer(report)
            } catch let error as BitwardenError {
                self?.showBitwardenFailure(error)
            } catch {
                self?.showBitwardenFailure(.commandFailed)
            }
        }
    }

    @objc private func installBitwardenCLI() {
        let alert = NSAlert()
        alert.messageText = "Bitwarden-CLI installieren"
        alert.informativeText =
            "ClipKnot führt „brew install bitwarden-cli“ aus. Das kann einige Minuten dauern."
        alert.addButton(withTitle: "Installieren")
        alert.addButton(withTitle: "Abbrechen")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        bitwardenInstallItem.isEnabled = false
        bitwardenStatusItem.title = "Bitwarden-CLI wird installiert …"
        let installer = bitwardenInstaller
        Task { [weak self] in
            do {
                try await installer.install()
                self?.bitwardenMessageItem.isHidden = true
            } catch let error as BitwardenInstallError {
                self?.showInstallFailure(error)
            } catch {
                self?.showInstallFailure(.failed)
            }
            self?.refreshBitwarden()
        }
    }

    private func showInstallFailure(_ error: BitwardenInstallError) {
        bitwardenMessageItem.title =
            switch error {
            case .failed: "Installation der Bitwarden-CLI fehlgeschlagen"
            case .timedOut: "Installation der Bitwarden-CLI dauert zu lange"
            }
        bitwardenMessageItem.isHidden = false
    }

    @objc private func transferToBitwarden() {
        guard let bitwarden else { return }
        bitwardenWork = .transferring
        Task { [weak self] in
            defer { self?.finishBitwardenWork() }
            do {
                self?.showTransfer(try await bitwarden.transferPending())
            } catch {
                self?.showBitwardenFailure(.commandFailed)
            }
        }
    }

    /// Ends the busy state and reloads the status, so the menu is right the moment work is done.
    private func finishBitwardenWork() {
        bitwardenWork = nil
        refreshBitwarden()
    }

    @objc private func lockBitwarden() {
        guard let bitwarden else { return }
        Task { await bitwarden.lock() }
    }

    private func showBitwardenFailure(_ error: BitwardenError) {
        bitwardenMessageItem.title = Self.describe(error)
        bitwardenMessageItem.isHidden = false
    }

    /// Shows the logo, dimmed while capture is paused. Without the logo files (a bare executable)
    /// it falls back to symbols.
    private func updateIcon() {
        guard let button = statusItem.button else { return }
        let paused = control?.isPaused ?? false
        let description = paused ? "\(AppInfo.name) pausiert" : AppInfo.name
        if let logo = MenuBarIcon.logo() {
            logo.accessibilityDescription = description
            button.image = logo
            button.appearsDisabled = paused
        } else {
            button.image = NSImage(
                systemSymbolName: paused ? "pause.circle" : "doc.on.clipboard",
                accessibilityDescription: description)
        }
        // The menu is closed while Bitwarden works, so the menu bar itself says what is going on.
        let busyText = BitwardenMenuAvailability(
            unlocked: bitwardenIsUnlocked, canUnlock: bitwardenCanUnlock, work: bitwardenWork
        ).menuBarText
        button.title = busyText.map { " " + $0 } ?? ""
        button.imagePosition = busyText == nil ? .imageOnly : .imageLeading
    }

    @objc private func togglePause() {
        do {
            try control?.togglePause()
        } catch {
            // Pausing still took effect; only the saved state is missing.
            showSaveProblem()
        }
        updateIcon()
    }

    /// The app in front, unless it is ClipKnot itself or has no bundle identifier.
    private static func frontmostForeignApp() -> (bundleID: String, name: String)? {
        guard let app = NSWorkspace.shared.frontmostApplication,
            let bundleID = app.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier
        else { return nil }
        return (bundleID, app.localizedName ?? bundleID)
    }

    @objc private func ignoreFrontmostApp() {
        guard let front = Self.frontmostForeignApp() else { return }
        do {
            try control?.addIgnoredApp(front.bundleID)
        } catch {
            showSaveProblem()
        }
    }

    @objc private func addContentRule() {
        let alert = NSAlert()
        alert.messageText = "Inhalte ignorieren"
        alert.informativeText =
            "Kopien, auf die dieser reguläre Ausdruck passt, werden nicht gespeichert (geprüft werden die ersten 20 000 Zeichen)."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "^intern-"
        alert.accessoryView = field
        alert.addButton(withTitle: "Hinzufügen")
        alert.addButton(withTitle: "Abbrechen")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else {
            return
        }
        do {
            try control?.addPattern(field.stringValue)
        } catch let error as CaptureControlError {
            showRuleError(error)
        } catch {
            showSaveProblem()
        }
    }

    @objc private func removeContentRule(_ sender: NSMenuItem) {
        guard let pattern = sender.representedObject as? String else { return }
        do {
            try control?.removePattern(pattern)
        } catch {
            showSaveProblem()
        }
    }

    private func showRuleError(_ error: CaptureControlError) {
        let alert = NSAlert()
        alert.messageText = "Regel nicht übernommen"
        switch error {
        case .invalidPattern: alert.informativeText = "Der reguläre Ausdruck ist ungültig."
        case .patternTooLong: alert.informativeText = "Der Ausdruck ist zu lang."
        case .patternTooSlow:
            alert.informativeText = "Der Ausdruck ist zu langsam auf normalem Text."
        case .tooManyPatterns: alert.informativeText = "Es sind höchstens 50 Regeln möglich."
        default: alert.informativeText = "Die Regel konnte nicht gespeichert werden."
        }
        alert.runModal()
    }

    /// Shown until the menu is opened again.
    private func showSaveProblem() {
        captureItem.title = "Einstellung konnte nicht gespeichert werden"
        captureItem.isEnabled = false
        captureItem.isHidden = false
    }

    @objc private func removeIgnoredApp(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        do {
            try control?.removeIgnoredApp(bundleID)
        } catch {
            showSaveProblem()
        }
    }

    /// Names installed apps the way Finder shows them, without the `.app` suffix.
    private static let appNames = AppNameResolver { bundleID in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            FileManager.default.displayName(atPath: $0.path)
                .replacingOccurrences(of: ".app", with: "", options: [.anchored, .backwards])
        }
    }

    private func refreshIgnoredApps() {
        let rules = control?.rules ?? IgnoreRules()
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for bundleID in rules.apps.sorted() {
            let item = NSMenuItem(
                title: "\(Self.appNames.name(for: bundleID)) – entfernen",
                action: #selector(removeIgnoredApp(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = bundleID
            submenu.addItem(item)
        }
        for pattern in rules.patterns {
            let item = NSMenuItem(
                title: "/\(pattern)/ – entfernen", action: #selector(removeContentRule(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = pattern
            submenu.addItem(item)
        }
        if submenu.numberOfItems > 0 { submenu.addItem(.separator()) }
        let add = NSMenuItem(
            title: "Inhaltsregel hinzufügen …", action: #selector(addContentRule), keyEquivalent: ""
        )
        add.target = self
        add.isEnabled = control != nil
        submenu.addItem(add)
        ignoredAppsItem.submenu = submenu
        ignoredAppsItem.isHidden = false
    }

    /// Tells the user that nothing is being recorded, so history does not silently stay empty.
    /// A `detail` makes the menu item clickable and shown in a dialog, so the title stays short.
    func showCaptureProblem(_ message: String, detail: String? = nil) {
        fatalProblem = message
        fatalProblemDetail = detail
        captureItem.title = message
        captureItem.isEnabled = detail != nil
        captureItem.isHidden = false
    }

    @objc private func showCaptureProblemDetail() {
        guard let detail = fatalProblemDetail else { return }
        let alert = NSAlert()
        alert.messageText = "Aufzeichnung inaktiv"
        alert.informativeText = detail
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    nonisolated static let readsSafariKey = "readsSafariContext"
    /// On unless the user turned it off. Safari's private windows cannot be told apart from
    /// normal ones, so the menu offers the switch.
    nonisolated static var readsSafari: Bool {
        UserDefaults.standard.object(forKey: readsSafariKey) as? Bool ?? true
    }

    private static func automationTitle(_ states: [String: AutomationState]) -> String {
        if states.isEmpty { return "Browser-Adressen: Automation erlauben …" }
        if states.values.contains(.denied) { return "Browser-Adressen: nicht erlaubt – öffnen …" }
        if states.values.contains(.notAsked) { return "Browser-Adressen: Automation erlauben …" }
        return "Browser-Adressen: erlaubt"
    }

    @objc private func toggleSafari() {
        UserDefaults.standard.set(!Self.readsSafari, forKey: Self.readsSafariKey)
    }

    @objc private func openAccessibilitySettings() {
        // Asking lists the app under Accessibility, which a reset of the permission removes. The
        // system dialog comes first; clicks after it open the settings pane as well.
        SystemContext.requestAccessibility()
        if hasAskedForAccessibility { openSettings("Privacy_Accessibility") }
        hasAskedForAccessibility = true
    }

    @objc private func openAutomationSettings() {
        Task.detached(priority: .userInitiated) {
            let states = SystemContext.requestAutomation()
            if states.isEmpty || states.values.contains(.denied) {
                await MainActor.run { self.openSettings("Privacy_Automation") }
            }
        }
    }

    private func openSettings(_ pane: String) {
        let address = "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    @objc private func toggleLaunchAtLogin() {
        launchAtLogin.toggle()
    }
}
