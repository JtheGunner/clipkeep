import AppKit
import ClipKnotCore
import Foundation
import Observation
import os

/// What the row of a note offers as its one action.
public enum NoteRowAction: Equatable, Sendable {
    /// Open the note as a floating panel.
    case detach
    /// The note is a panel already: bring its window to the front.
    case bringForward
    /// The app cannot open a panel.
    case unavailable
}

/// What a request to delete the selected note led to.
public enum NoteDeletionRequest: Equatable, Sendable {
    /// There is no note the list may delete.
    case nothing
    /// The note was empty and is gone.
    case deleted
    /// The note has text: the caller asks before it deletes.
    case needsConfirmation
}

/// The column the note table is sorted by.
public enum NoteSortKey: String, Sendable, Codable, CaseIterable {
    case title, window, updated, created
}

/// The state of the notes area: every stored note, the selected one and its editor. A note that
/// is open as a floating panel is edited there; the area only points to it, so one note never
/// has two editors.
@MainActor @Observable
public final class NotesAreaModel {
    private nonisolated static let logger = Logger(
        subsystem: "li.wuermli.clipknot", category: "notes")

    public private(set) var notes: [Note] = []
    /// What the list is filtered by; not stored. Survives `reload()`.
    public var searchText = ""
    public private(set) var selectedID: Int64?
    /// The editor of the selected note; nil when nothing is selected or the note is open as a
    /// floating panel.
    public private(set) var editor: NoteEditorModel?
    public private(set) var loadFailed = false
    public private(set) var sortKey: NoteSortKey = .updated
    public private(set) var ascending = false
    /// The notes that are open as floating panels. The app keeps it up to date.
    public var openPanelIDs: Set<Int64> = [] {
        didSet { if openPanelIDs != oldValue { panelsChanged() } }
    }
    /// Brings the panel of an open note to the front. Set by the app.
    @ObservationIgnored public var showPanel: ((Int64) -> Void)?
    /// Opens a stored note as a floating panel. Set by the app.
    @ObservationIgnored public var detachPanel: ((Int64) -> Void)?
    /// The text shown in the panel of an open note, nil when it has none. Set by the app.
    @ObservationIgnored public var panelText: ((Int64) -> String?)?
    /// Called after a note was copied.
    @ObservationIgnored public var onCopied: @MainActor (CopiedItem) -> Void = { _ in }

    /// The editors of notes whose text could not be saved, by note id, while they are not shown.
    private var keptEditors: [Int64: NoteEditorModel] = [:]
    private let store: NoteStore
    private let copyWriter: OwnCopyWriter
    /// The plain text, its folded form, title and length of each note for the search, the sort and
    /// the tooltip, so a keystroke, a click on a header or a tooltip never parses RTF. An entry
    /// is reused while the note's `updatedAt` and RTF size are unchanged.
    @ObservationIgnored private var searchIndex: [Int64: IndexedText] = [:]

    private struct IndexedText {
        let updatedAt: Date
        let rtfSize: Int
        let plain: String
        let folded: String
        let title: String
        let characterCount: Int
    }

    public init(store: NoteStore, copyWriter: OwnCopyWriter = OwnCopyWriter()) {
        self.store = store
        self.copyWriter = copyWriter
    }

    /// The notes whose text matches the search, in the order of the table. Text typed in the open
    /// editor is searchable and sortable once the editor wrote it and the list was reloaded.
    public var visibleNotes: [Note] {
        let terms = SearchTerms(searchText)
        let matching =
            terms.isEmpty
            ? notes
            : notes.filter { note in
                searchIndex[note.id].map { terms.matches(folded: $0.folded) } ?? false
            }
        return matching.sorted(by: areInOrder)
    }

    /// Sorts the table by a column. Notes that tie come last changed first.
    public func setSort(_ key: NoteSortKey, ascending: Bool) {
        sortKey = key
        self.ascending = ascending
    }

    /// The note's whole text without formatting, for the tooltip of its row.
    public func text(of id: Int64) -> String { searchIndex[id]?.plain ?? "" }

    /// How many characters the note's text has, for the length column.
    public func characterCount(of id: Int64) -> Int { searchIndex[id]?.characterCount ?? 0 }

    /// The length line under a note's title.
    public func lengthLabel(of id: Int64) -> String { "\(characterCount(of: id)) Zeichen" }

    /// Whether the note is open as a floating window, for the window column.
    public func isWindow(_ id: Int64) -> Bool { openPanelIDs.contains(id) }

    public var selected: Note? { notes.first { $0.id == selectedID } }

    public var selectedIsOpenInPanel: Bool { selectedID.map(openPanelIDs.contains) ?? false }

    // MARK: - Loading and selecting

    /// Reads the notes again, keeping the selection while the note exists. Pending edits of the
    /// open editor are written first, so the list shows them.
    public func reload() {
        editor?.flush()
        loadFailed = false
        do {
            notes = try store.all()
        } catch {
            Self.logger.error(
                "Loading notes failed: \(String(describing: error), privacy: .public)")
            notes = []
            loadFailed = true
        }
        refreshSearchIndex()
        // A note that is gone takes its text with it; a failed read says nothing about that.
        if !loadFailed, !keptEditors.isEmpty {
            let existing = Set(notes.map(\.id))
            keptEditors = keptEditors.filter { existing.contains($0.key) }
        }
        if let selectedID, !notes.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
        rebuildEditor()
    }

    public func select(_ id: Int64?) {
        let target = id.flatMap { id in notes.contains { $0.id == id } ? id : nil }
        selectedID = target
        // Reloading writes the old editor's pending edits and reads the stored notes again, so
        // the new editor starts from what is stored, not from a stale list entry.
        reload()
    }

    /// The list's selection setter. The list writes nil when the selected note drops out of the
    /// filtered rows; that must not close the editor, so the selection stays. Any other change
    /// selects as `select(_:)` does.
    public func selectFromList(_ id: Int64?) {
        if id == nil, isSelectionHiddenBySearch { return }
        select(id)
    }

    /// Whether a note is selected that the search hides.
    public var isSelectionHiddenBySearch: Bool {
        guard let selectedID else { return false }
        return !visibleNotes.contains { $0.id == selectedID }
    }

    /// Writes the pending edits of the open editor and tries the unsaved ones again; used when
    /// the window closes or the app quits.
    public func flush() {
        editor?.flush()
        for (id, kept) in keptEditors where !kept.flushAndCheckForLoss() {
            keptEditors[id] = nil
        }
    }

    /// How many notes of the area hold text that could not be saved. Panels are not counted.
    public var unsavedNoteCount: Int {
        keptEditors.count + (editor?.hasUnsavedText == true ? 1 : 0)
    }

    /// Adds an empty note to the list and selects it. It is not shown as a panel.
    public func createNote() {
        editor?.flush()
        searchText = ""
        do {
            let note = try store.create(color: nextColor())
            try store.setOpen(id: note.id, false)
        } catch {
            Self.logger.error(
                "Creating a note failed: \(String(describing: error), privacy: .public)")
            return
        }
        reload()
        select(notes.last?.id)
    }

    /// Whether the selected note can be turned into a floating panel: it is not one already and
    /// the app can open one.
    public var canDetachSelected: Bool {
        selectedID != nil && !selectedIsOpenInPanel && detachPanel != nil
    }

    /// Opens the selected note as a floating (sticky) note. Its pending edits are written first,
    /// so the panel starts from what the editor showed; the panel then owns the note. A note
    /// whose text cannot be saved stays here and says why.
    public func detachSelectedAsPanel() {
        guard canDetachSelected, let selectedID else { return }
        if let editor, editor.flushAndCheckForLoss() {
            editor.refuseDetaching()
            return
        }
        detachPanel?(selectedID)
    }

    /// What the row action of a note does, read by the row button and the context menu.
    public func rowAction(for id: Int64) -> NoteRowAction {
        if openPanelIDs.contains(id) { return .bringForward }
        return detachPanel == nil ? .unavailable : .detach
    }

    /// Runs the row action of a note. The note is selected first, so the action acts on the
    /// clicked row and not on the one selected before.
    public func performRowAction(for id: Int64) {
        let action = rowAction(for: id)
        guard action != .unavailable else { return }
        select(id)
        switch action {
        case .detach: detachSelectedAsPanel()
        case .bringForward: showSelectedPanel()
        case .unavailable: break
        }
    }

    public func showSelectedPanel() {
        guard let selectedID else { return }
        showPanel?(selectedID)
    }

    // MARK: - Deleting

    /// Deletes the selected note: an empty one at once, as the trash button of its editor does,
    /// any other only after the caller has asked. That includes a note whose stored content the
    /// editor cannot show. A note open as a window has no editor here, and a note the search
    /// hides is not deleted unseen.
    public func requestDeletionOfSelected() -> NoteDeletionRequest {
        guard let editor, !isSelectionHiddenBySearch else { return .nothing }
        // Not `editor.isEmpty`, which is also true while no text view is attached.
        guard editor.currentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !editor.storesUnshownContent
        else { return .needsConfirmation }
        return editor.delete() ? .deleted : .nothing
    }

    // MARK: - Copying

    /// Puts the plain text of a note on the pasteboard, including what is typed but not saved yet.
    /// A note holding only whitespace leaves the pasteboard alone. Returns whether text was copied.
    @discardableResult
    public func copyNote(_ id: Int64) -> Bool {
        guard let text = currentText(of: id),
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            copyWriter.copy(text)
        else { return false }
        onCopied(.note)
        return true
    }

    /// The newest text of a note: from its panel, else from the editor here, else as stored.
    private func currentText(of id: Int64) -> String? {
        if let text = panelText?(id) { return text }
        if let editor, editor.note.id == id { return editor.currentText }
        if let kept = keptEditors[id] { return kept.currentText }
        return notes.first { $0.id == id }.map(Self.plainText(of:))
    }

    // MARK: - Titles

    /// The first line of the note's text, or a stand-in for an empty note.
    public static func title(of note: Note) -> String {
        title(of: plainText(of: note))
    }

    private static func title(of text: String) -> String {
        let line =
            text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        if line.isEmpty { return "Leere Notiz" }
        return line.count > 60 ? String(line.prefix(59)) + "…" : line
    }

    /// The text of the note without formatting.
    static func plainText(of note: Note) -> String {
        NSAttributedString(rtf: note.rtf, documentAttributes: nil)?.string ?? ""
    }

    // MARK: - Private

    private func refreshSearchIndex() {
        var index: [Int64: IndexedText] = [:]
        for note in notes {
            if let known = searchIndex[note.id], known.updatedAt == note.updatedAt,
                known.rtfSize == note.rtf.count
            {
                index[note.id] = known
            } else {
                let text = Self.plainText(of: note)
                index[note.id] = IndexedText(
                    updatedAt: note.updatedAt, rtfSize: note.rtf.count, plain: text,
                    folded: SearchText.fold(text), title: Self.title(of: text),
                    characterCount: text.count)
            }
        }
        searchIndex = index
    }

    private func areInOrder(_ lhs: Note, _ rhs: Note) -> Bool {
        let order: ComparisonResult =
            switch sortKey {
            case .title:
                (searchIndex[lhs.id]?.title ?? "").localizedStandardCompare(
                    searchIndex[rhs.id]?.title ?? "")
            case .window: Self.compare(isWindow(lhs.id) ? 1 : 0, isWindow(rhs.id) ? 1 : 0)
            case .updated: Self.compare(lhs.updatedAt, rhs.updatedAt)
            case .created: Self.compare(lhs.createdAt, rhs.createdAt)
            }
        if order == .orderedSame {
            return lhs.updatedAt == rhs.updatedAt ? lhs.id > rhs.id : lhs.updatedAt > rhs.updatedAt
        }
        return (order == .orderedAscending) == ascending
    }

    private static func compare<Value: Comparable>(_ lhs: Value, _ rhs: Value) -> ComparisonResult {
        lhs == rhs ? .orderedSame : (lhs < rhs ? .orderedAscending : .orderedDescending)
    }

    private func nextColor() -> NoteColor {
        let colors = NoteColor.allCases
        return colors[notes.count % colors.count]
    }

    private func panelsChanged() {
        // A note that was just hidden or shown has new content or a new owner.
        reload()
    }

    private func rebuildEditor() {
        let note = selected.flatMap { openPanelIDs.contains($0.id) ? nil : $0 }
        if let editor, editor.note.id == note?.id { return }
        keepIfUnsaved(editor)
        editor = note.map { keptEditors.removeValue(forKey: $0.id) ?? makeEditor(for: $0) }
    }

    /// An editor about to be replaced stays when its text could not be saved.
    private func keepIfUnsaved(_ editor: NoteEditorModel?) {
        guard let editor, editor.hasUnsavedText,
            loadFailed || notes.contains(where: { $0.id == editor.note.id })
        else { return }
        keptEditors[editor.note.id] = editor
    }

    private func makeEditor(for note: Note) -> NoteEditorModel {
        let created = NoteEditorModel(note: note, store: store)
        created.onColorChanged = { [weak self, weak created] in
            // The list shows the new colour at once; the store write follows the editor's.
            guard let self, let created,
                let index = notes.firstIndex(where: { $0.id == created.note.id })
            else { return }
            notes[index].color = created.note.color
        }
        created.onDeleted = { [weak self] in
            self?.editor = nil
            self?.selectedID = nil
            self?.reload()
        }
        return created
    }
}
