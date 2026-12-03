import ClipKnotCore
import Foundation
import Observation
import os

/// The column the pasteboard table is sorted by.
public enum PasteboardSortKey: String, Sendable, Codable, CaseIterable {
    case name, entries, created
}

/// The state of the pasteboards area: the named pasteboards, the selected one and its entries.
@MainActor @Observable
public final class PasteboardsModel {
    private nonisolated static let logger = Logger(
        subsystem: "li.wuermli.clipknot", category: "pasteboards")
    private static let titleLength = 48
    /// The title of every way to remove an entry. It says that the entry itself is not deleted.
    static let removeEntryTitle = "Aus Pasteboard entfernen (bleibt in der Zwischenablage)"

    public private(set) var boards: [NamedPasteboard] = []
    /// What the list is filtered by; not stored. Survives `reload()`.
    public var searchText = ""
    public private(set) var selectedID: Int64?
    public private(set) var entries: [PasteboardEntry] = []
    /// The entry selected in the entry table; the Delete key acts on it.
    public var selectedEntryID: Int64?
    /// The entity of each entry's content that has one, for the entity column.
    public private(set) var entities: [Int64: RowEntity] = [:]
    /// The pixel size of each image whose thumbnail has been made, for the line under its title.
    public private(set) var imagePixelSizes: [Int64: PixelSize] = [:]
    public private(set) var sortKey: PasteboardSortKey = .name
    public private(set) var ascending = true
    /// Why the last change was refused, in words for the user; the view shows it and clears it.
    public var problem: String?

    /// Makes the thumbnail of a stored image, the same way the clipboard list does. Without
    /// one, image entries show a grey placeholder.
    public var thumbnailLoader: @MainActor (Int64, Int) async -> Thumbnail? = { _, _ in nil }

    /// Finds the entities of contents, the same way the clipboard list does. Without one, the
    /// entity column stays empty.
    public var entityLoader: ([Int64]) -> [Int64: RowEntity] = { _ in [:] }

    private let store: PasteboardStore

    public init(store: PasteboardStore) {
        self.store = store
    }

    /// The pasteboards whose name matches the search, in the order of the table.
    public var visibleBoards: [NamedPasteboard] {
        let terms = SearchTerms(searchText)
        let matching = terms.isEmpty ? boards : boards.filter { terms.matches($0.name) }
        return matching.sorted(by: areInOrder)
    }

    public func setPixelSize(_ size: PixelSize?, for contentID: Int64) {
        if imagePixelSizes[contentID] != size { imagePixelSizes[contentID] = size }
    }

    /// Sorts the table by a column. Pasteboards that tie are ordered by name, so the order never
    /// jumps around.
    public func setSort(_ key: PasteboardSortKey, ascending: Bool) {
        sortKey = key
        self.ascending = ascending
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

    /// The Delete key: removes the selected entry from the pasteboard, if there is one.
    public func removeSelectedEntry() {
        guard let selectedEntryID else { return }
        removeEntry(selectedEntryID)
    }

    /// The line under an entry's title: its size, or its type until an image's pixel size is known.
    public static func detailLine(of entry: PasteboardEntry, imageSize: PixelSize?) -> String {
        let preview = EntryPreview(kind: entry.kind, text: entry.text)
        return imageSize?.label
            ?? ClipboardRow.sizeLabel(text: entry.text, kind: entry.kind, preview: preview)
            ?? ClipboardRow.typeName(for: entry.kind)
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
            entities = [:]
            selectedEntryID = nil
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
        if !entries.contains(where: { $0.contentID == selectedEntryID }) { selectedEntryID = nil }
        entities = entityLoader(entries.map(\.contentID))
    }

    private func areInOrder(_ lhs: NamedPasteboard, _ rhs: NamedPasteboard) -> Bool {
        let order: ComparisonResult =
            switch sortKey {
            case .name: Self.compare(lhs.name, rhs.name)
            case .entries: Self.compare(lhs.entryCount, rhs.entryCount)
            case .created: Self.compare(lhs.createdAt, rhs.createdAt)
            }
        if order == .orderedSame {
            let byName = Self.compare(lhs.name, rhs.name)
            return byName == .orderedSame ? lhs.id < rhs.id : byName == .orderedAscending
        }
        return (order == .orderedAscending) == ascending
    }

    private static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.localizedStandardCompare(rhs)
    }

    private static func compare<Value: Comparable>(_ lhs: Value, _ rhs: Value) -> ComparisonResult {
        lhs == rhs ? .orderedSame : (lhs < rhs ? .orderedAscending : .orderedDescending)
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
