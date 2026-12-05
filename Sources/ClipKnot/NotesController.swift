import AppKit
import ClipKnotCore
import ClipKnotUI
import os

/// Owns the sticky note windows: opens the stored notes at launch, creates new ones and brings
/// hidden ones back. Notes live in their own table and are never a capture source.
@MainActor
final class NotesController {
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "notes")

    private let store: NoteStore
    private var panels: [Int64: NotePanelController] = [:] {
        didSet { area?.openPanelIDs = Set(panels.keys) }
    }
    private weak var area: NotesAreaModel?
    private var isActive = true

    init(store: NoteStore) {
        self.store = store
    }

    /// Opens every note that was open when the app last ran.
    func restore() {
        do {
            guard isActive else { return }
            for note in try store.all() where note.isOpen && panels[note.id] == nil { open(note) }
        } catch {
            Self.logger.error(
                "Loading notes failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Switches the sticky notes on or off with the Notes module. Off hides the open panels
    /// without touching the stored notes; on shows them again.
    func setActive(_ active: Bool) {
        isActive = active
        for panel in panels.values { panel.setVisible(active) }
        // Notes that were open at launch while the module was off open now.
        if active { restore() }
    }

    /// A new note in the next colour, offset from the last one so notes do not stack exactly.
    func newNote() {
        guard isActive else { return }
        do {
            let colors = NoteColor.allCases
            let colour = colors[panels.count % colors.count]
            let offset = Double(panels.count % 8) * 28
            let frame = NoteFrame(
                x: NoteFrame.standard.x + offset, y: NoteFrame.standard.y - offset,
                width: NoteFrame.standard.width, height: NoteFrame.standard.height)
            let note = try store.create(color: colour, frame: frame)
            open(note).focus()
        } catch {
            Self.logger.error(
                "Creating a note failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Connects the notes area, which lists every stored note, to the panels: the area shows
    /// which notes are open as panels, can bring one to the front and reads the text typed in it.
    func attach(area: NotesAreaModel) {
        self.area = area
        area.showPanel = { [weak self] id in self?.panels[id]?.focus() }
        area.detachPanel = { [weak self] id in self?.detach(noteID: id) }
        area.panelText = { [weak self] id in self?.panels[id]?.editor.currentText }
        area.openPanelIDs = Set(panels.keys)
    }

    /// Opens a stored note as a sticky note again. It stays open at the next launch.
    private func detach(noteID: Int64) {
        guard isActive, panels[noteID] == nil else { return }
        do {
            try store.setOpen(id: noteID, true)
            guard let note = try store.all().first(where: { $0.id == noteID }) else { return }
            open(note).focus()
        } catch {
            Self.logger.error(
                "Opening a note as a panel failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// The editors of the note windows, hidden ones included.
    var editors: [NoteEditorModel] { panels.values.map(\.editor) }

    /// Writes pending edits of all open notes; called when the app quits.
    func flush() {
        for panel in panels.values { panel.flush() }
        area?.flush()
    }

    @discardableResult
    private func open(_ note: Note) -> NotePanelController {
        let panel = NotePanelController(note: note, store: store)
        panel.onClosed = { [weak self] id in self?.panels[id] = nil }
        panels[note.id] = panel
        panel.show()
        return panel
    }
}
