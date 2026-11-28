import AppKit
import ClipKnotCore
import os

/// The "Pasteboards" submenu of the status menu: create, rename and delete pasteboards, and per
/// entry set or clear its shortcut or remove it from the pasteboard. Entries are added to a
/// pasteboard in the history window.
@MainActor
final class PasteboardMenuController: NSObject, NSMenuDelegate {
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "pasteboards")
    private static let entryLimit = 30
    private static let titleLength = 48

    /// Which pasteboard, and optionally which entry, a menu item acts on.
    private final class Target: NSObject {
        let pasteboardID: Int64
        let contentID: Int64?

        init(pasteboardID: Int64, contentID: Int64? = nil) {
            self.pasteboardID = pasteboardID
            self.contentID = contentID
        }
    }

    private let store: PasteboardStore
    let item = NSMenuItem(title: "Pasteboards", action: nil, keyEquivalent: "")

    init(store: PasteboardStore) {
        self.store = store
        super.init()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.submenu = menu
        item.image = Symbols.image("rectangle.stack", nil)
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Only the top-level submenu is rebuilt; nested menus are rebuilt with it.
        guard menu === item.submenu else { return }
        menu.removeAllItems()
        add("Neues Pasteboard …", #selector(createPasteboard), to: menu)
        let boards: [NamedPasteboard]
        do {
            boards = try store.list()
        } catch {
            Self.logger.error("Listing failed: \(String(describing: error), privacy: .public)")
            return
        }
        if !boards.isEmpty { menu.addItem(.separator()) }
        for board in boards {
            let entry = NSMenuItem(
                title: "\(board.name) (\(board.entryCount))", action: nil, keyEquivalent: "")
            entry.submenu = submenu(for: board)
            menu.addItem(entry)
        }
    }

    private func submenu(for board: NamedPasteboard) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        add(
            "Umbenennen …", #selector(renamePasteboard(_:)), Target(pasteboardID: board.id),
            to: menu)
        add("Löschen …", #selector(deletePasteboard(_:)), Target(pasteboardID: board.id), to: menu)
        let entries = (try? store.entries(in: board.id)) ?? []
        if !entries.isEmpty { menu.addItem(.separator()) }
        for entry in entries.prefix(Self.entryLimit) {
            let suffix = entry.shortcut.map { "  [\($0)]" } ?? ""
            let row = NSMenuItem(
                title: Self.title(of: entry.text) + suffix, action: nil, keyEquivalent: "")
            row.submenu = submenu(for: entry)
            menu.addItem(row)
        }
        return menu
    }

    private func submenu(for entry: PasteboardEntry) -> NSMenu {
        let target = Target(pasteboardID: entry.pasteboardID, contentID: entry.contentID)
        let menu = NSMenu()
        menu.autoenablesItems = false
        add("Kürzel festlegen …", #selector(setShortcut(_:)), target, to: menu)
        if entry.shortcut != nil {
            add("Kürzel entfernen", #selector(clearShortcut(_:)), target, to: menu)
        }
        add("Aus Pasteboard entfernen", #selector(removeEntry(_:)), target, to: menu)
        return menu
    }

    private func add(_ title: String, _ action: Selector, _ target: Target? = nil, to menu: NSMenu)
    {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        entry.representedObject = target
        menu.addItem(entry)
    }

    private static func title(of text: String) -> String {
        let line =
            text.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return line.count > titleLength ? String(line.prefix(titleLength - 1)) + "…" : line
    }

    // MARK: - Actions

    @objc private func createPasteboard() {
        guard let name = Self.prompt("Neues Pasteboard", "Name des Pasteboards", "Anlegen", "")
        else { return }
        perform { try store.create(name: name) }
    }

    @objc private func renamePasteboard(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? Target,
            let current = (try? store.list())?.first(where: { $0.id == target.pasteboardID }),
            let name = Self.prompt(
                "Pasteboard umbenennen", "Neuer Name", "Umbenennen", current.name)
        else { return }
        perform { try store.rename(id: target.pasteboardID, to: name) }
    }

    @objc private func deletePasteboard(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? Target,
            let board = (try? store.list())?.first(where: { $0.id == target.pasteboardID })
        else { return }
        let alert = NSAlert()
        alert.messageText = "Pasteboard „\(board.name)“ löschen?"
        alert.informativeText =
            "Die Einträge bleiben im Verlauf, sind aber nicht mehr vor dem automatischen Aufräumen geschützt und verlieren ihre Kürzel."
        alert.addButton(withTitle: "Löschen")
        alert.addButton(withTitle: "Abbrechen")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        perform { try store.delete(id: board.id) }
    }

    @objc private func setShortcut(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? Target, let contentID = target.contentID,
            let shortcut = Self.prompt(
                "Kürzel festlegen",
                "Ein Wort aus Buchstaben, Ziffern, - oder _. In der Suchpalette einfach eintippen, der Eintrag steht dann ganz oben.",
                "Festlegen", "")
        else { return }
        perform {
            try store.setShortcut(shortcut, contentID: contentID, in: target.pasteboardID)
        }
    }

    @objc private func clearShortcut(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? Target, let contentID = target.contentID
        else { return }
        perform { try store.setShortcut(nil, contentID: contentID, in: target.pasteboardID) }
    }

    @objc private func removeEntry(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? Target, let contentID = target.contentID
        else { return }
        perform { try store.remove(contentID: contentID, from: target.pasteboardID) }
    }

    /// Runs a change and says why it was refused.
    private func perform(_ change: () throws -> Void) {
        do {
            try change()
        } catch let error as PasteboardError {
            Self.show(Self.message(for: error))
        } catch {
            Self.logger.error("Change failed: \(String(describing: error), privacy: .public)")
            Self.show("Die Änderung konnte nicht gespeichert werden.")
        }
    }

    private static func message(for error: PasteboardError) -> String {
        switch error {
        case .emptyName: "Der Name darf nicht leer sein."
        case .nameTaken(let name): "Ein Pasteboard „\(name)“ gibt es schon."
        case .notFound: "Das Pasteboard oder der Eintrag existiert nicht mehr."
        case .invalidShortcut:
            "Ein Kürzel besteht aus einem Wort mit Buchstaben, Ziffern, - oder _ (höchstens \(PasteboardStore.maximumShortcutLength) Zeichen)."
        case .shortcutTaken(let shortcut, let name):
            "Das Kürzel „\(shortcut)“ gehört schon zu einem Eintrag im Pasteboard „\(name)“."
        case .entryNotInPasteboard: "Der Eintrag ist nicht mehr in diesem Pasteboard."
        }
    }

    private static func show(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Pasteboard nicht geändert"
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private static func prompt(
        _ title: String, _ detail: String, _ confirm: String, _ initial: String
    )
        -> String?
    {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = initial
        alert.accessoryView = field
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Abbrechen")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }
}
