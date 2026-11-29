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

    init(store: NoteStore) {
        self.store = store
    }

    /// Opens every note that was open when the app last ran.
    func restore() {
        do {
            for note in try store.all() where note.isOpen { open(note) }
        } catch {
            Self.logger.error(
                "Loading notes failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// A new note in the next colour, offset from the last one so notes do not stack exactly.
    func newNote() {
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
    /// which notes are open as panels and can bring one to the front.
    func attach(area: NotesAreaModel) {
        self.area = area
        area.showPanel = { [weak self] id in self?.panels[id]?.focus() }
        area.openPanelIDs = Set(panels.keys)
    }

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
