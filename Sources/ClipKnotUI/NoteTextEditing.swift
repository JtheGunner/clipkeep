import AppKit
import ClipKnotCore

/// The formatting commands of a note, applied to its text view. The text rules (markers, list
/// continuation, table blocks) live in `NoteText`; this applies them without losing the
/// formatting of the rest of the line.
@MainActor
enum NoteTextEditing {
    static let tableSizes: [(title: String, columns: Int, rows: Int)] = [
        ("2 Spalten × 3 Zeilen", 2, 3), ("3 Spalten × 4 Zeilen", 3, 4),
        ("4 Spalten × 5 Zeilen", 4, 5),
    ]
    private static let tabWidth: CGFloat = 80

    static var baseFont: NSFont { .systemFont(ofSize: 14) }

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: baseFont, .foregroundColor: NSColor.black]
    }

    static func toggleTrait(_ trait: NSFontTraitMask, in textView: NSTextView) {
        let manager = NSFontManager.shared
        let range = textView.selectedRange()
        let base = textView.typingAttributes[.font] as? NSFont ?? baseFont
        guard range.length > 0, let storage = textView.textStorage else {
            let has = manager.traits(of: base).contains(trait)
            textView.typingAttributes[.font] =
                has
                ? manager.convert(base, toNotHaveTrait: trait)
                : manager.convert(base, toHaveTrait: trait)
            return
        }
        let first =
            storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont ?? base
        let remove = manager.traits(of: first).contains(trait)
        guard textView.shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttribute(.font, in: range) { value, subrange, _ in
            let font = value as? NSFont ?? base
            let converted =
                remove
                ? manager.convert(font, toNotHaveTrait: trait)
                : manager.convert(font, toHaveTrait: trait)
            storage.addAttribute(.font, value: converted, range: subrange)
        }
        storage.endEditing()
        textView.didChangeText()
    }

    /// Applies a line-wise marker change to the paragraphs of the selection by inserting or
    /// removing only the marker, so the formatting of the rest of the line stays.
    static func switchLines(in textView: NSTextView, _ transform: ([String]) -> [String]) {
        guard let storage = textView.textStorage else { return }
        let text = storage.string as NSString
        let block = text.paragraphRange(for: textView.selectedRange())
        var ranges: [NSRange] = []
        var lines: [String] = []
        text.enumerateSubstrings(in: block, options: [.byParagraphs, .substringNotRequired]) {
            _, range, _, _ in
            ranges.append(range)
        }
        if ranges.isEmpty { ranges = [NSRange(location: block.location, length: 0)] }
        for range in ranges { lines.append(text.substring(with: range)) }
        let changed = transform(lines)
        guard changed.count == lines.count else { return }
        guard textView.shouldChangeText(in: block, replacementString: nil) else { return }
        storage.beginEditing()
        for index in ranges.indices.reversed() {
            let old = lines[index]
            let new = changed[index]
            let start = ranges[index].location
            if new.count > old.count {
                let marker = String(new.prefix(new.count - old.count))
                let attributes: [NSAttributedString.Key: Any] =
                    start < storage.length
                    ? storage.attributes(at: start, effectiveRange: nil) : textView.typingAttributes
                storage.insert(
                    NSAttributedString(string: marker, attributes: attributes), at: start)
            } else if new.count < old.count {
                let removed = String(old.prefix(old.count - new.count))
                storage.deleteCharacters(
                    in: NSRange(location: start, length: (removed as NSString).length))
            }
        }
        storage.endEditing()
        textView.didChangeText()
    }

    /// Inserts a tab-separated block with tab stops. NSTextView's own table support is limited
    /// and unreliable inside a small editor, so the table is a simple aligned block.
    static func insertTable(sizeIndex: Int, in textView: NSTextView) {
        guard tableSizes.indices.contains(sizeIndex), let storage = textView.textStorage else {
            return
        }
        let size = tableSizes[sizeIndex]
        var block = NoteText.tableBlock(rows: size.rows, columns: size.columns)
        let location = textView.selectedRange().location
        let text = storage.string as NSString
        if location > 0, text.character(at: location - 1) != 10 { block = "\n" + block }
        let style = NSMutableParagraphStyle()
        style.tabStops = (1...12).map {
            NSTextTab(textAlignment: .left, location: CGFloat($0) * tabWidth)
        }
        style.defaultTabInterval = tabWidth
        let range = NSRange(location: location, length: textView.selectedRange().length)
        guard textView.shouldChangeText(in: range, replacementString: block) else { return }
        var attributes = baseAttributes
        attributes[.paragraphStyle] = style
        let attributed = NSMutableAttributedString(string: block, attributes: attributes)
        storage.replaceCharacters(in: range, with: attributed)
        textView.didChangeText()
        textView.setSelectedRange(NSRange(location: range.location + attributed.length, length: 0))
        textView.typingAttributes = baseAttributes
    }

    /// Return continues a bullet or checklist, and ends the list on an empty item. Returns
    /// whether the key was handled.
    static func handleNewline(in textView: NSTextView) -> Bool {
        guard textView.selectedRange().length == 0 else { return false }
        let text = textView.string as NSString
        let caret = textView.selectedRange().location
        let lineRange = text.lineRange(for: NSRange(location: caret, length: 0))
        let line = text.substring(with: lineRange).trimmingCharacters(in: .newlines)
        switch NoteText.continuation(afterLine: line) {
        case .none:
            return false
        case .marker(let marker):
            textView.insertText("\n" + marker, replacementRange: textView.selectedRange())
            return true
        case .endList:
            let lineLength = (line as NSString).length
            let range = NSRange(location: lineRange.location, length: lineLength)
            if textView.shouldChangeText(in: range, replacementString: "") {
                textView.textStorage?.replaceCharacters(in: range, with: "")
                textView.didChangeText()
            }
            return true
        }
    }
}
