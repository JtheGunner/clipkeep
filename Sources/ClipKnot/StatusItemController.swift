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
    private let settingsItem = NSMenuItem()
    private let captureItem = NSMenuItem()
    private let pasteboardAccess: any PasteboardAccessProvider
    private let pasteboardItem = NSMenuItem()
    private let pauseItem = NSMenuItem()
    private let paletteItem = NSMenuItem()
    private var palette: PaletteController?
    private let snippetPaletteItem = NSMenuItem()
    private let pastePreviousItem = NSMenuItem()
    private let pasteWithLastFilterItem = NSMenuItem()
    private var hotKeys: HotKeyRegistry?
    private var quickPaste: QuickPasteController?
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
        menu.addItem(pastePreviousItem)

        pasteWithLastFilterItem.title = "Aktuellen Eintrag mit letztem Filter einfügen"
        pasteWithLastFilterItem.target = self
        pasteWithLastFilterItem.action = #selector(pasteWithLastFilter)
        pasteWithLastFilterItem.isEnabled = false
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
        menu.addItem(.separator())

        newNoteItem.title = "Neue Notiz"
        newNoteItem.target = self
        newNoteItem.action = #selector(createNote)
        newNoteItem.isEnabled = false
        menu.addItem(newNoteItem)
        showNotesItem.title = "Alle Notizen anzeigen"
        showNotesItem.target = self
        showNotesItem.action = #selector(showAllNotes)
        showNotesItem.isEnabled = false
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
        pastePreviousItem.image = Symbols.image("arrow.uturn.backward", nil)
        pasteWithLastFilterItem.image = Symbols.image("line.3.horizontal.decrease", nil)
        newNoteItem.image = Symbols.image("note.text.badge.plus", nil)
        showNotesItem.image = Symbols.image("note.text", nil)

        settingsItem.title = "Einstellungen …"
        settingsItem.image = Symbols.image("gearshape", nil)
        settingsItem.target = self
        settingsItem.action = #selector(openSettings)
        menu.addItem(settingsItem)

        captureItem.target = self
        captureItem.action = #selector(showCaptureProblemDetail)
        captureItem.isEnabled = false
        captureItem.isHidden = true
        menu.addItem(captureItem)

        pasteboardItem.target = self
        pasteboardItem.action = #selector(openSettings)
        pasteboardItem.isHidden = true
        menu.addItem(pasteboardItem)

        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: "ClipKnot beenden", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        quit.image = Symbols.image("xmark.circle", nil)
        menu.addItem(quit)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshShortcutTitles()
        let paused = control?.isPaused ?? false
        pauseItem.title = paused ? "Aufzeichnung fortsetzen" : "Aufzeichnung pausieren"
        pauseItem.image = Symbols.image(paused ? "play" : "pause", nil)
        captureItem.title = fatalProblem ?? ""
        captureItem.isEnabled = fatalProblemDetail != nil
        captureItem.isHidden = fatalProblem == nil
        refreshPasteboardAccess()
        updateIcon()
    }

    /// Warns when macOS asks before each clipboard read or forbids it, since capture then sees nothing.
    private func refreshPasteboardAccess() {
        let hint = pasteboardAccess.current().hint
        pasteboardItem.title = hint ?? ""
        pasteboardItem.isHidden = hint == nil
    }

    /// Enables the pause item once the database is open.
    func attach(control: CaptureControl) {
        self.control = control
        pauseItem.isEnabled = true
        updateIcon()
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

    /// Enables the quick-paste items and shows each shortcut in its title.
    func attach(hotKeys: HotKeyRegistry, quickPaste: QuickPasteController) {
        self.hotKeys = hotKeys
        self.quickPaste = quickPaste
        pastePreviousItem.isEnabled = true
        pasteWithLastFilterItem.isEnabled = true
    }

    /// The areas that read the database can be opened once it is open.
    func enableDatabaseAreas() {
        historyItem.isEnabled = true
        importItem.isEnabled = true
        removeImportItem.isEnabled = true
    }

    /// Each item shows its current combination, or says another app holds it.
    private func refreshShortcutTitles() {
        guard let hotKeys else { return }
        let titles: [(NSMenuItem, ShortcutAction)] = [
            (paletteItem, .openPalette), (snippetPaletteItem, .openSnippetPalette),
            (newNoteItem, .newNote), (pastePreviousItem, .pastePreviousItem),
            (pasteWithLastFilterItem, .pasteWithLastFilter),
        ]
        for (item, action) in titles {
            item.title = hotKeys.menuTitle(action.title, for: action)
        }
    }

    // MARK: - Actions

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

    @objc private func pastePrevious() {
        // The menu is still closing; the app that was in front gets the paste afterwards.
        DispatchQueue.main.async { [quickPaste] in quickPaste?.pastePrevious() }
    }

    @objc private func pasteWithLastFilter() {
        DispatchQueue.main.async { [quickPaste] in quickPaste?.pasteWithLastFilter() }
    }

    /// Opens the main window on the area it showed last.
    @objc private func openMainWindow() {
        mainWindow.show(mainWindow.state.selectedArea)
    }

    @objc private func openSettings() {
        DispatchQueue.main.async { [mainWindow] in mainWindow.show(.settings) }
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
}
