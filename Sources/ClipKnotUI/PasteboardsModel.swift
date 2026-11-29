import ClipKnotCore
import Foundation
import Observation
import os

/// The state of the pasteboards area: the named pasteboards, the selected one and its entries.
@MainActor @Observable
public final class PasteboardsModel {
    private nonisolated static let logger = Logger(
        subsystem: "li.wuermli.clipknot", category: "pasteboards")
    private static let titleLength = 48

    public private(set) var boards: [NamedPasteboard] = []
    /// What the list is filtered by; not stored. Survives `reload()`.
    public var searchText = ""
    public private(set) var selectedID: Int64?
    public private(set) var entries: [PasteboardEntry] = []
    /// Why the last change was refused, in words for the user; the view shows it and clears it.
    public var problem: String?

    /// Makes the thumbnail of a stored image, the same way the clipboard list does. Without
    /// one, image entries show a grey placeholder.
    public var thumbnailLoader: @MainActor (Int64, Int) async -> Thumbnail? = { _, _ in nil }

    private let store: PasteboardStore

    public init(store: PasteboardStore) {
        self.store = store
    }

    /// The pasteboards whose name matches the search, in list order.
    public var visibleBoards: [NamedPasteboard] {
        let terms = SearchTerms(searchText)
        guard !terms.isEmpty else { return boards }
        return boards.filter { terms.matches($0.name) }
    }

    /// The selected pasteboard, unless the search hides it. Deleting acts on this one only.
    public var selectedVisibleBoard: NamedPasteboard? {
        visibleBoards.first { $0.id == selectedID }
    }

    /// Reads everything again. The selection stays while its pasteboard exists, otherwise the
    /// first visible pasteboard is selected.
    public func reload() {
        do {
            boards = try store.list()
        } catch {
            Self.logger.error("Listing failed: \(String(describing: error), privacy: .public)")
            boards = []
            problem = "Die Pasteboards konnten nicht geladen werden."
        }
        if let selectedID, !boards.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
        if selectedID == nil { selectedID = visibleBoards.first?.id }
        loadEntries()
    }

    public func select(_ id: Int64?) {
        selectedID = id
        loadEntries()
    }

    /// The list's selection setter. The list writes nil when the selected pasteboard drops out of
    /// the filtered rows; the selection and its entries stay then.
    public func selectFromList(_ id: Int64?) {
        if id == nil, selectedID != nil, selectedVisibleBoard == nil { return }
        select(id)
    }

    /// Creates a pasteboard and selects it. The search is cleared, so the new one is visible.
    @discardableResult
    public func create(name: String) -> Bool {
        change {
            let board = try store.create(name: name)
            searchText = ""
            selectedID = board.id
        }
    }

    @discardableResult
    public func rename(id: Int64, to name: String) -> Bool {
        change { try store.rename(id: id, to: name) }
    }

    /// Deletes a pasteboard without selecting it first, so a row action on another row leaves
    /// the selection alone. Deleting the selected one selects the first remaining one.
    public func delete(id: Int64) {
        if change({ try store.delete(id: id) }), selectedID == id {
            selectedID = nil
            reload()
        }
    }

    /// Sets the shortcut of an entry of the selected pasteboard.
    @discardableResult
    public func setShortcut(_ shortcut: String, for contentID: Int64) -> Bool {
        guard let selectedID else { return false }
        return change { try store.setShortcut(shortcut, contentID: contentID, in: selectedID) }
    }

    public func clearShortcut(for contentID: Int64) {
        guard let selectedID else { return }
        change { try store.setShortcut(nil, contentID: contentID, in: selectedID) }
    }

    public func removeEntry(_ contentID: Int64) {
        guard let selectedID else { return }
        change { try store.remove(contentID: contentID, from: selectedID) }
    }

    /// How many entries a pasteboard holds, for its list row.
    public static func countLabel(_ count: Int) -> String {
        switch count {
        case 0: "Keine Einträge"
        case 1: "1 Eintrag"
        default: "\(count) Einträge"
        }
    }

    /// The first line of an entry, shortened for a list row.
    public static func title(of text: String) -> String {
        let line =
            text.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return line.count > titleLength ? String(line.prefix(titleLength - 1)) + "…" : line
    }

    // MARK: - Private

    /// Runs a change, reloads on success and records why it was refused otherwise.
    @discardableResult
    private func change(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            problem = nil
            reload()
            return true
        } catch let error as PasteboardError {
            problem = Self.message(for: error)
        } catch {
            Self.logger.error("Change failed: \(String(describing: error), privacy: .public)")
            problem = "Die Änderung konnte nicht gespeichert werden."
        }
        return false
    }

    private func loadEntries() {
        guard let selectedID else {
            entries = []
            return
        }
        do {
            entries = try store.entries(in: selectedID)
        } catch {
            Self.logger.error(
                "Loading entries failed: \(String(describing: error), privacy: .public)")
            entries = []
            problem = "Die Einträge konnten nicht geladen werden."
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
}
