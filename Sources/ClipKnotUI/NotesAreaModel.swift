import AppKit
import ClipKnotCore
import Foundation
import Observation
import os

/// The state of the notes area: every stored note, the selected one and its editor. A note that
/// is open as a floating panel is edited there; the area only points to it, so one note never
/// has two editors.
@MainActor @Observable
public final class NotesAreaModel {
    private nonisolated static let logger = Logger(
        subsystem: "li.wuermli.clipknot", category: "notes")

    public private(set) var notes: [Note] = []
    public private(set) var selectedID: Int64?
    /// The editor of the selected note; nil when nothing is selected or the note is open as a
    /// floating panel.
    public private(set) var editor: NoteEditorModel?
    public private(set) var loadFailed = false
    /// The notes that are open as floating panels. The app keeps it up to date.
    public var openPanelIDs: Set<Int64> = [] {
        didSet { if openPanelIDs != oldValue { panelsChanged() } }
    }
    /// Brings the panel of an open note to the front. Set by the app.
    @ObservationIgnored public var showPanel: ((Int64) -> Void)?
    /// Opens a stored note as a floating panel. Set by the app.
    @ObservationIgnored public var detachPanel: ((Int64) -> Void)?

    private let store: NoteStore

    public init(store: NoteStore) {
        self.store = store
    }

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

    /// Writes the pending edits of the open editor; used when the window closes or the app quits.
    public func flush() { editor?.flush() }

    /// Adds an empty note to the list and selects it. It is not shown as a panel.
    public func createNote() {
        editor?.flush()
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
    /// so the panel starts from what the editor showed; the panel then owns the note.
    public func detachSelectedAsPanel() {
        guard canDetachSelected, let selectedID else { return }
        editor?.flush()
        detachPanel?(selectedID)
    }

    public func showSelectedPanel() {
        guard let selectedID else { return }
        showPanel?(selectedID)
    }

    // MARK: - Titles

    /// The first line of the note's text, or a stand-in for an empty note.
    public static func title(of note: Note) -> String {
        let text = NSAttributedString(rtf: note.rtf, documentAttributes: nil)?.string ?? ""
        let line =
            text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        if line.isEmpty { return "Leere Notiz" }
        return line.count > 60 ? String(line.prefix(59)) + "…" : line
    }

    // MARK: - Private

    private func nextColor() -> NoteColor {
        let colors = NoteColor.allCases
        return colors[notes.count % colors.count]
    }

    private func panelsChanged() {
        // A note that was just hidden or shown has new content or a new owner.
        reload()
    }

    private func rebuildEditor() {
        guard let note = selected, !openPanelIDs.contains(note.id) else {
            editor = nil
            return
        }
        if let editor, editor.note.id == note.id { return }
        let created = NoteEditorModel(note: note, store: store)
        created.onDeleted = { [weak self] in
            self?.editor = nil
            self?.selectedID = nil
            self?.reload()
        }
        editor = created
    }
}
