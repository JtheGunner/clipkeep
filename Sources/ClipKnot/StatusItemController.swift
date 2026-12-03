import AppKit
import ClipKnotCore
import ClipKnotUI
import os

/// Owns the menu bar icon and its short menu: the places worth one click, pausing the capture,
/// the settings and quit. Everything else lives in the main window.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let mainWindow: MainWindowCoordinator
    private let pasteboardAccess: any PasteboardAccessProvider
    private let clipboardItem = NSMenuItem()
    private let snippetsItem = NSMenuItem()
    /// One item per search palette; shown while its module is on.
    private var paletteItems: [PaletteMenuEntry: NSMenuItem] = [:]
    private let paletteSeparator = NSMenuItem.separator()
    private var palette: PaletteController?
    private var hotKeys: HotKeyRegistry?
    private let newNoteItem = NSMenuItem()
    private let showNotesItem = NSMenuItem()
    private let pauseItem = NSMenuItem()
    private let settingsItem = NSMenuItem()
    /// Shown only while something keeps ClipKnot from recording; hidden otherwise.
    private let captureItem = NSMenuItem()
    private let pasteboardItem = NSMenuItem()
    private var notes: NotesController?
    private var modules: ModuleSwitches?
    private let notesSeparator = NSMenuItem.separator()
    private var control: CaptureControl?
    private var fatalProblem: String?
    private var fatalProblemDetail: String?

    init(
        mainWindow: MainWindowCoordinator,
        pasteboardAccess: any PasteboardAccessProvider = SystemPasteboardAccessProvider()
    ) {
        self.mainWindow = mainWindow
        self.pasteboardAccess = pasteboardAccess
        super.init()
        updateIcon()
        statusItem.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        configure(clipboardItem, "Zwischenablage öffnen", "clock", #selector(openClipboard))
        configure(snippetsItem, "Snippets öffnen", "curlybraces", #selector(openSnippets))
        menu.addItem(clipboardItem)
        menu.addItem(snippetsItem)
        menu.addItem(.separator())

        for entry in PaletteMenuEntry.allCases {
            let item = NSMenuItem()
            configure(item, entry.title, "magnifyingglass", #selector(openPalette(_:)))
            item.representedObject = entry
            item.isHidden = true
            paletteItems[entry] = item
            menu.addItem(item)
        }
        paletteSeparator.isHidden = true
        menu.addItem(paletteSeparator)

        configure(newNoteItem, "Neue Notiz", "note.text.badge.plus", #selector(createNote))
        configure(showNotesItem, "Alle Notizen anzeigen", "note.text", #selector(showAllNotes))
        newNoteItem.isEnabled = false
        menu.addItem(newNoteItem)
        menu.addItem(showNotesItem)
        menu.addItem(notesSeparator)

        configure(pauseItem, "Aufnahme pausieren", "pause", #selector(togglePause))
        pauseItem.isEnabled = false
        menu.addItem(pauseItem)
        configure(settingsItem, "Einstellungen", "gearshape", #selector(openSettings))
        menu.addItem(settingsItem)

        for item in [captureItem, pasteboardItem] {
            item.isHidden = true
            menu.addItem(item)
        }
        captureItem.target = self
        captureItem.action = #selector(showCaptureProblemDetail)
        pasteboardItem.target = self
        pasteboardItem.action = #selector(openPermissionSettings)

        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: "ClipKnot beenden", action: #selector(quitApplication), keyEquivalent: "")
        quit.target = self
        quit.image = Symbols.image("xmark.circle", nil)
        menu.addItem(quit)
        return menu
    }

    /// The only way to end the app: the shortcut in the application menu just closes the window.
    @objc private func quitApplication() {
        guard BackgroundPresence.quitAction(from: .statusMenu) == .terminate else { return }
        NSApp.terminate(nil)
    }

    private func configure(
        _ item: NSMenuItem, _ title: String, _ symbol: String, _ action: Selector
    ) {
        item.title = title
        item.image = Symbols.image(symbol, nil)
        item.target = self
        item.action = action
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let notesOn = modules?.isEnabled(.notes) ?? true
        for item in [newNoteItem, showNotesItem, notesSeparator] { item.isHidden = !notesOn }
        snippetsItem.isHidden = !(modules?.isEnabled(.snippets) ?? true)
        updatePaletteItems()
        let paused = control?.isPaused ?? false
        pauseItem.title = paused ? "Aufnahme fortsetzen" : "Aufnahme pausieren"
        pauseItem.image = Symbols.image(paused ? "play" : "pause", nil)
        captureItem.title = fatalProblem ?? ""
        captureItem.isEnabled = fatalProblemDetail != nil
        captureItem.isHidden = fatalProblem == nil
        // Warns when macOS asks before each clipboard read or forbids it, since capture then sees
        // nothing.
        let hint = pasteboardAccess.current().hint
        pasteboardItem.title = hint ?? ""
        pasteboardItem.isHidden = hint == nil
        updateIcon()
    }

    /// Shows the palette items whose module is on, each with the shortcut that opens it.
    private func updatePaletteItems() {
        guard palette != nil else { return }
        let offered = PaletteMenuEntry.available(isEnabled: { modules?.isEnabled($0) ?? true })
        paletteSeparator.isHidden = offered.isEmpty
        for (entry, item) in paletteItems {
            item.isHidden = !offered.contains(entry)
            let shortcut = entry.shortcutAction.flatMap { hotKeys?.configuration.shortcut(for: $0) }
            item.keyEquivalent = shortcut?.menuKeyCharacter ?? ""
            item.keyEquivalentModifierMask = shortcut.map(Self.menuModifiers) ?? []
        }
    }

    private static func menuModifiers(_ shortcut: KeyShortcut) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if shortcut.modifiers.contains(.control) { flags.insert(.control) }
        if shortcut.modifiers.contains(.option) { flags.insert(.option) }
        if shortcut.modifiers.contains(.shift) { flags.insert(.shift) }
        if shortcut.modifiers.contains(.command) { flags.insert(.command) }
        return flags
    }

    /// Enables the pause item once the database is open.
    func attach(control: CaptureControl) {
        self.control = control
        pauseItem.isEnabled = true
        updateIcon()
    }

    func attach(palette: PaletteController, hotKeys: HotKeyRegistry) {
        self.palette = palette
        self.hotKeys = hotKeys
    }

    func attach(modules: ModuleSwitches) {
        self.modules = modules
    }

    func attach(notes: NotesController) {
        self.notes = notes
        newNoteItem.isEnabled = true
    }

    // MARK: - Actions

    @objc private func createNote() {
        DispatchQueue.main.async { [notes] in notes?.newNote() }
    }

    @objc private func showAllNotes() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.notes) }
    }

    @objc private func openClipboard() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.clipboard) }
    }

    @objc private func openSnippets() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.snippets) }
    }

    @objc private func openPalette(_ sender: NSMenuItem) {
        guard let entry = sender.representedObject as? PaletteMenuEntry else { return }
        let mode: PaletteMode =
            switch entry {
            case .clipboard: .clipboard
            case .snippets: .snippets
            case .templates: .templates
            case .queue: .queue
            }
        DispatchQueue.main.async { [palette] in palette?.show(mode: mode) }
    }

    @objc private func openSettings() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.settings) }
    }

    /// The clipboard access hint is explained under the system permissions of the general pane.
    @objc private func openPermissionSettings() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.showSettings(.general) }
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

    /// Shows the logo, dimmed while capture is paused. Without the logo files (a bare executable)
    /// it falls back to symbols.
    func updateIcon() {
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
        button.imagePosition = .imageOnly
    }

    /// Shown until the menu is opened again.
    private func showSaveProblem() {
        captureItem.title = "Einstellung konnte nicht gespeichert werden"
        captureItem.isEnabled = false
        captureItem.isHidden = false
    }

    /// Tells the user that nothing is being recorded, so clipboard history does not silently stay empty.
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
}
