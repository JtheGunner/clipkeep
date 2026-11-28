import AppKit
import ClipKnotCore
import os

extension NoteColor {
    /// Pastel paper colours; the text is always dark, whatever the system appearance.
    var paperColor: NSColor {
        switch self {
        case .yellow: NSColor(srgbRed: 1.00, green: 0.95, blue: 0.64, alpha: 1)
        case .green: NSColor(srgbRed: 0.79, green: 0.94, blue: 0.71, alpha: 1)
        case .blue: NSColor(srgbRed: 0.75, green: 0.88, blue: 1.00, alpha: 1)
        case .pink: NSColor(srgbRed: 1.00, green: 0.79, blue: 0.86, alpha: 1)
        case .purple: NSColor(srgbRed: 0.86, green: 0.79, blue: 1.00, alpha: 1)
        }
    }
}

/// A panel that can take the keyboard although it floats above other apps' windows.
private final class NotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The text view of a note. A click on the box of a checklist line ticks it.
private final class NoteTextView: NSTextView {
    override func mouseDown(with event: NSEvent) {
        if toggleTickIfBoxClicked(event) { return }
        super.mouseDown(with: event)
    }

    private func toggleTickIfBoxClicked(_ event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        let text = string as NSString
        guard index <= text.length, text.length > 0 else { return false }
        let lineStart = text.lineRange(
            for: NSRange(location: min(index, text.length - 1), length: 0)
        )
        .location
        // The insertion point lies on the box or right behind it.
        guard index == lineStart || index == lineStart + 1 else { return false }
        let line = text.substring(
            with: text.lineRange(for: NSRange(location: lineStart, length: 0)))
        guard NoteText.checklistState(of: line) != nil else { return false }
        let box = String(NoteText.togglingTick(line).prefix(1))
        let range = NSRange(location: lineStart, length: 1)
        guard shouldChangeText(in: range, replacementString: box),
            let storage = textStorage
        else { return false }
        storage.replaceCharacters(
            in: range,
            with: NSAttributedString(
                string: box, attributes: storage.attributes(at: lineStart, effectiveRange: nil)))
        didChangeText()
        return true
    }
}

/// One floating sticky note: a panel with a small toolbar and a rich text view, saved to the
/// database a moment after every change.
@MainActor
final class NotePanelController: NSObject, NSWindowDelegate, NSTextViewDelegate {
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "notes")
    private static let saveDelay: TimeInterval = 0.6
    private static let tableSizes: [(title: String, columns: Int, rows: Int)] = [
        ("2 Spalten × 3 Zeilen", 2, 3), ("3 Spalten × 4 Zeilen", 3, 4),
        ("4 Spalten × 5 Zeilen", 4, 5),
    ]
    private static let tabWidth: CGFloat = 80

    private let store: NoteStore
    private(set) var note: Note
    private let panel: NotePanel
    private let textView = NoteTextView()
    private let backgroundView = NSView()
    private var saveTask: Task<Void, Never>?
    /// What changed since the last write; nothing is written for a note that was only viewed.
    private var pending = NotePendingChanges()
    private var isLoading = true
    /// Called when the note was closed or deleted, so the owner can forget this window.
    var onClosed: ((Int64) -> Void)?

    init(note: Note, store: NoteStore) {
        self.note = note
        self.store = store
        let screens = Self.visibleScreens()
        let frame = note.frame.sanitised(screens: screens)
        panel = NotePanel(
            contentRect: NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height),
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .fullSizeContentView],
            backing: .buffered, defer: false)
        super.init()
        configurePanel()
        buildContent()
        load()
        applyColor()
        isLoading = false
        panel.delegate = self
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func focus() {
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
    }

    /// Writes any pending change at once; used when the app quits.
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        writePending()
    }

    // MARK: - Setup

    private static func visibleScreens() -> [NoteFrame] {
        NSScreen.screens.map {
            let area = $0.visibleFrame
            return NoteFrame(
                x: area.origin.x, y: area.origin.y, width: area.width, height: area.height)
        }
    }

    private func configurePanel() {
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .aqua)
        panel.minSize = NSSize(width: NoteFrame.minimumWidth, height: NoteFrame.minimumHeight)
        panel.setAccessibilityLabel("Notiz")
    }

    private func buildContent() {
        backgroundView.wantsLayer = true

        textView.delegate = self
        textView.isRichText = true
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textColor = .black
        textView.insertionPointColor = .black
        textView.font = .systemFont(ofSize: 14)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.setAccessibilityLabel("Notiztext")

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = textView
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let toolbar = NSStackView(views: [
            symbolButton("bold", "Fett", #selector(toggleBold)),
            symbolButton("italic", "Kursiv", #selector(toggleItalic)),
            symbolButton("list.bullet", "Liste", #selector(toggleBullets)),
            symbolButton("checklist", "Checkliste", #selector(toggleChecklist)),
            tableButton(),
            NSView(),
            colorButton(),
            symbolButton("trash", "Notiz löschen …", #selector(deleteNote)),
        ])
        toolbar.orientation = .horizontal
        toolbar.spacing = 2
        toolbar.translatesAutoresizingMaskIntoConstraints = false

        backgroundView.addSubview(toolbar)
        backgroundView.addSubview(scroll)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: backgroundView.topAnchor, constant: 4),
            toolbar.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor, constant: 6),
            toolbar.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor, constant: -6),
            toolbar.heightAnchor.constraint(equalToConstant: 24),
            scroll.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 2),
            scroll.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor),
        ])
        panel.contentView = backgroundView
    }

    private func symbolButton(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)
                ?? NSImage(),
            target: self, action: action)
        configure(button, label: label)
        return button
    }

    private func configure(_ button: NSButton, label: String) {
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.contentTintColor = .black
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    private func tableButton() -> NSButton {
        let button = symbolButton("tablecells", "Tabelle einfügen", #selector(showTableMenu(_:)))
        return button
    }

    private func colorButton() -> NSButton {
        symbolButton("paintpalette", "Farbe", #selector(showColorMenu(_:)))
    }

    private func load() {
        let attributed: NSAttributedString
        if note.rtf.isEmpty {
            attributed = NSAttributedString(
                string: "",
                attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black])
        } else if let loaded = NSAttributedString(rtf: note.rtf, documentAttributes: nil) {
            attributed = loaded
        } else {
            // Unreadable RTF: show an empty note rather than losing the window; the stored data
            // is only replaced when the user types.
            Self.logger.error("Note \(self.note.id, privacy: .public) has unreadable RTF")
            attributed = NSAttributedString(string: "")
        }
        textView.textStorage?.setAttributedString(attributed)
        textView.typingAttributes = [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black,
        ]
    }

    private func applyColor() {
        backgroundView.layer?.backgroundColor = note.color.paperColor.cgColor
        panel.backgroundColor = note.color.paperColor
    }

    // MARK: - Formatting

    @objc private func toggleBold() { toggleTrait(.boldFontMask) }
    @objc private func toggleItalic() { toggleTrait(.italicFontMask) }

    private func toggleTrait(_ trait: NSFontTraitMask) {
        let manager = NSFontManager.shared
        let range = textView.selectedRange()
        let base = textView.typingAttributes[.font] as? NSFont ?? .systemFont(ofSize: 14)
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

    @objc private func toggleBullets() {
        switchLines { NoteText.switchingBullets($0) }
    }

    @objc private func toggleChecklist() {
        switchLines { NoteText.switchingChecklist($0) }
    }

    /// Applies a line-wise marker change to the paragraphs of the selection by inserting or
    /// removing only the marker, so the formatting of the rest of the line stays.
    private func switchLines(_ transform: ([String]) -> [String]) {
        guard let storage = textView.textStorage else { return }
        let text = storage.string as NSString
        let selection = textView.selectedRange()
        let block = text.paragraphRange(for: selection)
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

    @objc private func showTableMenu(_ sender: NSButton) {
        let menu = NSMenu()
        for (index, size) in Self.tableSizes.enumerated() {
            let item = NSMenuItem(
                title: size.title, action: #selector(insertTable(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    /// Inserts a tab-separated block with tab stops. NSTextView's own table support is limited
    /// and unreliable inside a small editor, so the table is a simple aligned block.
    @objc private func insertTable(_ sender: NSMenuItem) {
        guard Self.tableSizes.indices.contains(sender.tag), let storage = textView.textStorage
        else {
            return
        }
        let size = Self.tableSizes[sender.tag]
        var block = NoteText.tableBlock(rows: size.rows, columns: size.columns)
        let location = textView.selectedRange().location
        let text = storage.string as NSString
        if location > 0, text.character(at: location - 1) != 10 { block = "\n" + block }
        let style = NSMutableParagraphStyle()
        style.tabStops = (1...12).map {
            NSTextTab(textAlignment: .left, location: CGFloat($0) * Self.tabWidth)
        }
        style.defaultTabInterval = Self.tabWidth
        let range = NSRange(location: location, length: textView.selectedRange().length)
        guard textView.shouldChangeText(in: range, replacementString: block) else { return }
        let attributed = NSMutableAttributedString(
            string: block,
            attributes: [
                .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black,
                .paragraphStyle: style,
            ])
        storage.replaceCharacters(in: range, with: attributed)
        textView.didChangeText()
        textView.setSelectedRange(NSRange(location: range.location + attributed.length, length: 0))
        textView.typingAttributes = [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black,
        ]
    }

    // MARK: - Colour and deletion

    @objc private func showColorMenu(_ sender: NSButton) {
        let menu = NSMenu()
        for color in NoteColor.allCases {
            let item = NSMenuItem(
                title: color.displayName, action: #selector(pickColor(_:)), keyEquivalent: "")
            item.target = self
            item.tag = color.rawValue
            item.state = color == note.color ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func pickColor(_ sender: NSMenuItem) {
        guard let color = NoteColor(rawValue: sender.tag) else { return }
        note.color = color
        applyColor()
        do {
            try store.setColor(id: note.id, color)
        } catch {
            Self.logger.error(
                "Saving the note colour failed: \(String(describing: error), privacy: .public)")
        }
    }

    @objc private func deleteNote() {
        let isEmpty = textView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !isEmpty {
            let alert = NSAlert()
            alert.messageText = "Notiz löschen?"
            alert.informativeText = "Die Notiz wird endgültig gelöscht."
            alert.addButton(withTitle: "Löschen")
            alert.addButton(withTitle: "Abbrechen")
            alert.alertStyle = .warning
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        saveTask?.cancel()
        do {
            try store.delete(id: note.id)
        } catch {
            Self.logger.error(
                "Deleting a note failed: \(String(describing: error), privacy: .public)")
            return
        }
        let id = note.id
        panel.delegate = nil
        panel.close()
        onClosed?(id)
    }

    // MARK: - Saving

    func textDidChange(_ notification: Notification) {
        guard !isLoading else { return }
        pending.contentChanged()
        scheduleSave()
    }

    /// Return continues a bullet or checklist, and ends the list on an empty item.
    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.insertNewline(_:)),
            textView.selectedRange().length == 0
        else { return false }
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

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.saveDelay))
            guard !Task.isCancelled else { return }
            self?.writePending()
        }
    }

    private func writePending() {
        if pending.content { saveContent() }
        if pending.frame { saveFrame() }
    }

    private func saveContent() {
        guard let storage = textView.textStorage else { return }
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
        let frame = panel.frame
        do {
            try store.setFrame(
                id: note.id,
                NoteFrame(
                    x: frame.origin.x, y: frame.origin.y, width: frame.width, height: frame.height))
            pending.frameSaved()
        } catch {
            Self.logger.error(
                "Saving the note position failed: \(String(describing: error), privacy: .public)")
        }
    }

    func windowDidMove(_ notification: Notification) { frameChanged() }
    func windowDidResize(_ notification: Notification) { frameChanged() }

    /// Moving and resizing fire many events; the write is debounced like the text.
    private func frameChanged() {
        guard !isLoading else { return }
        pending.frameChanged()
        scheduleSave()
    }

    /// The close button hides the note; it stays stored and comes back with «Alle Notizen anzeigen».
    func windowWillClose(_ notification: Notification) {
        flush()
        do {
            try store.setOpen(id: note.id, false)
        } catch {
            Self.logger.error(
                "Closing a note failed: \(String(describing: error), privacy: .public)")
        }
        onClosed?(note.id)
    }
}
