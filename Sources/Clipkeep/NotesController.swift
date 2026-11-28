import AppKit
import ClipkeepCore
import os

/// Owns the sticky note windows: opens the stored notes at launch, creates new ones and brings
/// hidden ones back. Notes live in their own table and are never a capture source.
@MainActor
final class NotesController {
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "notes")

    private let store: NoteStore
    private var panels: [Int64: NotePanelController] = [:]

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

    /// Shows every stored note, including hidden ones, and returns how many there are.
    @discardableResult
    func showAll() -> Int {
        do {
            try store.openAll()
            let notes = try store.all()
            for note in notes {
                if let panel = panels[note.id] {
                    panel.show()
                } else {
                    open(note)
                }
            }
            return notes.count
        } catch {
            Self.logger.error(
                "Showing notes failed: \(String(describing: error), privacy: .public)")
            return 0
        }
    }

    /// Writes pending edits of all open notes; called when the app quits.
    func flush() {
        for panel in panels.values { panel.flush() }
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
