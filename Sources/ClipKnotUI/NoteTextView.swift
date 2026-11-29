import AppKit
import ClipKnotCore

/// The text view of a note. A click on the box of a checklist line ticks it.
final class NoteTextView: NSTextView {
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if toggleTick(atInsertionIndex: characterIndexForInsertion(at: point)) { return }
        super.mouseDown(with: event)
    }

    /// Ticks or unticks the checklist line when `index` lies on its box or right behind it.
    /// Returns whether a box was toggled.
    func toggleTick(atInsertionIndex index: Int) -> Bool {
        let text = string as NSString
        guard index <= text.length, text.length > 0 else { return false }
        let lineStart = text.lineRange(
            for: NSRange(location: min(index, text.length - 1), length: 0)
        )
        .location
        guard index == lineStart || index == lineStart + 1 else { return false }
        let line = text.substring(
            with: text.lineRange(for: NSRange(location: lineStart, length: 0)))
        guard NoteText.checklistState(of: line) != nil else { return false }
        let box = String(NoteText.togglingTick(line).prefix(1))
        let range = NSRange(location: lineStart, length: 1)
        guard shouldChangeText(in: range, replacementString: box), let storage = textStorage
        else { return false }
        storage.replaceCharacters(
            in: range,
            with: NSAttributedString(
                string: box, attributes: storage.attributes(at: lineStart, effectiveRange: nil)))
        didChangeText()
        return true
    }
}
