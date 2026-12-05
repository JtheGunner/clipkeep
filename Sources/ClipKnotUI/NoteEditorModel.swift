import AppKit
import ClipKnotCore
import Observation
import os

/// One note being edited, in a floating panel or in the notes area: its text view, its colour
/// and the debounced saving. Text and position are written a moment after every change; a note
/// that was only viewed is never rewritten.
@MainActor @Observable
public final class NoteEditorModel {
    private nonisolated static let logger = Logger(
        subsystem: "li.wuermli.clipknot", category: "notes")

    public private(set) var note: Note
    /// Called after the note was deleted, so the owner can drop its window or list entry.
    @ObservationIgnored public var onDeleted: (() -> Void)?
    /// Called when the colour changed, so a window shell can repaint its background.
    @ObservationIgnored public var onColorChanged: (() -> Void)?

    @ObservationIgnored weak var textView: NSTextView?
    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private let saveDelay: Duration
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// What changed since the last write; nothing is written for a note that was only viewed.
    @ObservationIgnored private var pending = NotePendingChanges()
    @ObservationIgnored private var latestFrame: NoteFrame?

    public init(note: Note, store: NoteStore, saveDelay: Duration = .milliseconds(600)) {
        self.note = note
        self.store = store
        self.saveDelay = saveDelay
    }

    public var color: NoteColor { note.color }

    /// The text as typed, saved or not; the stored text while no text view is loaded.
    public var currentText: String { textView?.string ?? loadedText().string }

    /// Whether the note holds nothing but whitespace.
    public var isEmpty: Bool {
        (textView?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether the stored RTF holds something the editor cannot show: it cannot be read, or it
    /// holds a picture or object, which reading RTF drops without a trace. An empty editor then
    /// does not mean an empty note.
    var storesUnshownContent: Bool {
        guard !note.rtf.isEmpty else { return false }
        guard NSAttributedString(rtf: note.rtf, documentAttributes: nil) != nil else { return true }
        // `\pict` also covers the one inside a `\shppict` group.
        return [#"\pict"#, #"\object"#, #"\NeXTGraphic"#].contains {
            note.rtf.range(of: Data($0.utf8)) != nil
        }
    }

    /// The stored text. Unreadable RTF shows an empty note rather than losing the window; the
    /// stored data is only replaced when the user types.
    func loadedText() -> NSAttributedString {
        guard !note.rtf.isEmpty else {
            return NSAttributedString(string: "", attributes: NoteTextEditing.baseAttributes)
        }
        if let loaded = NSAttributedString(rtf: note.rtf, documentAttributes: nil) {
            return loaded
        }
        Self.logger.error("Note \(self.note.id, privacy: .public) has unreadable RTF")
        return NSAttributedString(string: "")
    }

    /// Puts the caret into the text, so typing starts at once.
    public func focusText() {
        guard let textView, let window = textView.window else { return }
        window.makeFirstResponder(textView)
    }

    // MARK: - Saving

    func contentChanged() {
        pending.contentChanged()
        scheduleSave()
    }

    public func frameChanged(_ frame: NoteFrame) {
        latestFrame = frame
        pending.frameChanged()
        scheduleSave()
    }

    /// Writes any pending change at once; used when the note is closed, the selection moves or
    /// the app quits.
    public func flush() {
        saveTask?.cancel()
        saveTask = nil
        writePending()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled else { return }
            self?.writePending()
        }
    }

    private func writePending() {
        if pending.content { saveContent() }
        if pending.frame { saveFrame() }
    }

    private func saveContent() {
        guard let storage = textView?.textStorage else { return }
        let range = NSRange(location: 0, length: storage.length)
        guard
            let data = try? storage.data(
                from: range,
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        else { return }
        do {
            try store.setContent(id: note.id, rtf: data)
            note.rtf = data
            pending.contentSaved()
        } catch NoteError.tooLarge {
            Self.logger.error("A note is too large to save")
        } catch {
            Self.logger.error(
                "Saving a note failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func saveFrame() {
        guard let latestFrame else { return }
        do {
            try store.setFrame(id: note.id, latestFrame)
            pending.frameSaved()
        } catch {
            Self.logger.error(
                "Saving the note position failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Colour, closing and deletion

    public func setColor(_ color: NoteColor) {
        note.color = color
        onColorChanged?()
        do {
            try store.setColor(id: note.id, color)
        } catch {
            Self.logger.error(
                "Saving the note colour failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Hides the note: pending edits are written and the note stays stored.
    public func close() {
        flush()
        do {
            try store.setOpen(id: note.id, false)
        } catch {
            Self.logger.error(
                "Closing a note failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Deletes the note for good. Returns whether it is gone; the caller has asked before.
    @discardableResult
    public func delete() -> Bool {
        saveTask?.cancel()
        saveTask = nil
        pending = NotePendingChanges()
        do {
            try store.delete(id: note.id)
        } catch {
            Self.logger.error(
                "Deleting a note failed: \(String(describing: error), privacy: .public)")
            return false
        }
        onDeleted?()
        return true
    }

    // MARK: - Formatting

    public func toggleBold() { textView.map { NoteTextEditing.toggleTrait(.boldFontMask, in: $0) } }
    public func toggleItalic() {
        textView.map { NoteTextEditing.toggleTrait(.italicFontMask, in: $0) }
    }
    public func toggleBullets() {
        textView.map { view in
            NoteTextEditing.switchLines(in: view) { NoteText.switchingBullets($0) }
        }
    }
    public func toggleChecklist() {
        textView.map { view in
            NoteTextEditing.switchLines(in: view) { NoteText.switchingChecklist($0) }
        }
    }
    public func insertTable(sizeIndex: Int) {
        textView.map { NoteTextEditing.insertTable(sizeIndex: sizeIndex, in: $0) }
    }

    public static var tableSizeTitles: [String] { NoteTextEditing.tableSizes.map(\.title) }
}
