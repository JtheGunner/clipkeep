import AppKit
import ClipKnotCore
import os

/// What the palette searches.
enum PaletteMode {
    case clipboard
    case snippets
    case templates
    /// The paste queue, in paste order.
    case queue
}

/// The rounded bar behind the palette's search field. Its fill is resolved in `updateLayer`, so it
/// follows a switch between light and dark without any extra bookkeeping.
private final class PaletteFieldBar: NSView {
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        }
    }
}

/// A panel that can take keyboard input without making ClipKnot the active app.
private final class PalettePanel: NSPanel {
    /// Offered each key equivalent first; returns whether it handled the key.
    var onKeyEquivalent: (@MainActor (NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }

    /// Key equivalents reach the window before the field editor, so a handled Command+Delete
    /// never deletes query text. Unhandled, it falls through to the field as usual.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKeyEquivalent?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// The floating search palette: type to search, arrows to choose, Return to paste, Esc to close,
/// Tab to switch between clipboard history, snippets and the paste queue, Command+Return to queue an
/// entry, Command+Delete to delete a snippet or remove a queued entry.
@MainActor
final class PaletteController: NSObject, NSTextFieldDelegate, NSTableViewDataSource,
    NSTableViewDelegate, NSWindowDelegate
{
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "palette")
    private static let width = Metrics.Window.paletteWidth
    private var rowHeight: CGFloat { Theme.rowHeight(Metrics.Row.palette) }
    private static let visibleRows: CGFloat = 8

    private let clipboard: any PaletteSource
    private let snippets: any PaletteSource
    private let templates: any PaletteSource
    private let queueRows: any PaletteSource
    private let queue: PasteQueue
    private let deleteSnippet: (Int64) throws -> Void
    private let pasteCoordinator: PasteCoordinator
    private let pasteControl: PasteControl
    private let suggestions: PasteSuggestions?
    private let lastFilter: LastFilterStore?
    private let loadImage: (Int64) throws -> PasteboardImage?
    private let loadFlavours: (Int64) throws -> [String: Data]
    private let notice = NoticeHUD()
    /// The app that was in front when the palette opened; Return pastes into it.
    private var pasteTarget: PasteTarget?
    private let panel: PalettePanel
    private let field = NSTextField()
    private let fieldBar = PaletteFieldBar()
    private let switcher = NSSegmentedControl()
    private static var fieldHeight: CGFloat { Theme.controlHeight(Metrics.PaletteField.height) }
    private let table = PaletteTableView()
    private let imagePreview = PalettePreviewPanel()
    private var appearanceObserver: NSObjectProtocol?
    private var rows: [PaletteRow] = []
    private(set) var mode: PaletteMode = .clipboard
    /// The modes in Tab order, which is also the order of the switcher segments.
    private static let modeOrder: [PaletteMode] = [.clipboard, .snippets, .templates, .queue]
    /// What the switcher currently shows.
    private var switcherState: PaletteSwitcher<PaletteMode> = PaletteSwitcher(
        order: [], active: .clipboard, isAvailable: { _ in true })
    /// Whether a mode may be shown; the snippet and template modes follow their modules.
    var isModeAvailable: (PaletteMode) -> Bool = { _ in true }
    /// The user's custom filters, read each time the filter menu opens.
    var customFilters: () -> [CustomFilter] = { [] }

    init(
        clipboard: any PaletteSource, snippets: any PaletteSource, templates: any PaletteSource,
        queue: PasteQueue,
        deleteSnippet: @escaping (Int64) throws -> Void,
        pasteControl: PasteControl, suggestions: PasteSuggestions? = nil,
        lastFilter: LastFilterStore? = nil,
        loadImage: @escaping (Int64) throws -> PasteboardImage? = { _ in nil },
        loadFlavours: @escaping (Int64) throws -> [String: Data] = { _ in [:] },
        pasteCoordinator: PasteCoordinator = PasteCoordinator(
            writer: OwnCopyWriter(), system: SystemPaste())
    ) {
        self.clipboard = clipboard
        self.snippets = snippets
        self.templates = templates
        self.queue = queue
        queueRows = PasteQueueSource(queue: queue)
        self.deleteSnippet = deleteSnippet
        self.pasteControl = pasteControl
        self.suggestions = suggestions
        self.lastFilter = lastFilter
        self.loadImage = loadImage
        self.loadFlavours = loadFlavours
        self.pasteCoordinator = pasteCoordinator
        panel = PalettePanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 400),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered, defer: true)
        super.init()
        buildPanel()
        appearanceObserver = Theme.observe { [weak self] in self?.applyAppearance() }
    }

    /// Restyles the open or hidden palette after the user changed the look.
    private func applyAppearance() {
        field.font = Typography.paletteInput
        table.rowHeight = rowHeight
        table.reloadData()
        resizePanel()
    }

    private func buildPanel() {
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.delegate = self
        panel.onKeyEquivalent = { [weak self] event in self?.handleKeyEquivalent(event) ?? false }

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Metrics.Radius.panel
        background.layer?.masksToBounds = true

        field.placeholderString = Self.placeholder(for: mode)
        field.font = Typography.paletteInput
        field.focusRingType = .none
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false

        fieldBar.wantsLayer = true
        fieldBar.layer?.cornerRadius = Metrics.PaletteField.cornerRadius
        fieldBar.layer?.cornerCurve = .continuous
        fieldBar.translatesAutoresizingMaskIntoConstraints = false
        let icon = NSImageView()
        icon.image = NSImage(
            systemSymbolName: "magnifyingglass", accessibilityDescription: "Suche")?
            .withSymbolConfiguration(
                .init(pointSize: Metrics.PaletteField.iconSize, weight: .regular))
        icon.contentTintColor = .secondaryLabelColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        fieldBar.addSubview(icon)
        fieldBar.addSubview(field)

        switcher.segmentStyle = .rounded
        switcher.trackingMode = .selectOne
        switcher.target = self
        switcher.action = #selector(switcherClicked)
        // A click never takes keyboard focus from the search field.
        switcher.refusesFirstResponder = true
        switcher.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("entry"))
        column.width = Self.width - 2 * (Metrics.Space.xs + Metrics.Space.s)
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = rowHeight
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        table.selectionHighlightStyle = .regular
        table.style = .inset
        // Keyboard focus stays in the search field, so Esc and Return always reach it.
        table.refusesFirstResponder = true
        table.onHover = { [weak self] index in self?.hovered(row: index) }

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        background.addSubview(fieldBar)
        background.addSubview(switcher)
        background.addSubview(scroll)
        NSLayoutConstraint.activate([
            fieldBar.topAnchor.constraint(
                equalTo: background.topAnchor, constant: Metrics.PaletteField.outerMargin),
            fieldBar.leadingAnchor.constraint(
                equalTo: background.leadingAnchor, constant: Metrics.PaletteField.outerMargin),
            fieldBar.trailingAnchor.constraint(
                equalTo: background.trailingAnchor, constant: -Metrics.PaletteField.outerMargin),
            // The panel height is computed from this height; without it the field takes the
            // height of its large font and is taller than the room reserved for it.
            fieldBar.heightAnchor.constraint(equalToConstant: Self.fieldHeight),
            icon.leadingAnchor.constraint(
                equalTo: fieldBar.leadingAnchor, constant: Metrics.PaletteField.innerInset),
            icon.centerYAnchor.constraint(equalTo: fieldBar.centerYAnchor),
            field.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Metrics.Space.s),
            field.trailingAnchor.constraint(
                equalTo: fieldBar.trailingAnchor, constant: -Metrics.PaletteField.innerInset),
            field.centerYAnchor.constraint(equalTo: fieldBar.centerYAnchor),
            switcher.topAnchor.constraint(
                equalTo: fieldBar.bottomAnchor, constant: Metrics.PaletteField.outerMargin),
            switcher.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            switcher.heightAnchor.constraint(equalToConstant: Metrics.PaletteField.switcherHeight),
            scroll.topAnchor.constraint(
                equalTo: switcher.bottomAnchor, constant: Metrics.PaletteField.outerMargin),
            scroll.leadingAnchor.constraint(
                equalTo: background.leadingAnchor, constant: Metrics.Space.xs),
            scroll.trailingAnchor.constraint(
                equalTo: background.trailingAnchor, constant: -Metrics.Space.xs),
            scroll.bottomAnchor.constraint(
                equalTo: background.bottomAnchor, constant: -Metrics.PaletteField.outerMargin),
        ])
        panel.contentView = background
    }

    var isVisible: Bool { panel.isVisible }

    /// Hides the palette when it is open in `mode`; otherwise shows it in `mode`.
    func toggle(mode: PaletteMode) {
        if isVisible && self.mode == mode {
            hide()
        } else {
            show(mode: mode)
        }
    }

    func show(mode: PaletteMode = .clipboard) {
        if !isVisible { pasteTarget = Self.frontmostForeignTarget() }
        setMode(isModeAvailable(mode) ? mode : .clipboard)
        field.stringValue = ""
        reload(query: "")
        position()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    func hide() {
        imagePreview.hide()
        panel.orderOut(nil)
    }

    /// Shows a larger preview of an image entry beside the palette while the mouse is over its
    /// row, and removes it when the mouse is over any other row or leaves the list.
    private func hovered(row index: Int) {
        guard rows.indices.contains(index), rows[index].preview == .image else {
            imagePreview.hide()
            return
        }
        imagePreview.show(
            contentID: rows[index].contentID, loadImage: loadImage, beside: panel.frame)
    }

    /// Upper third of the screen the mouse is on.
    private func position() {
        let mouse = NSEvent.mouseLocation
        let screen =
            NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        resizePanel()
        let size = panel.frame.size
        panel.setFrameOrigin(
            NSPoint(x: area.midX - size.width / 2, y: area.maxY - size.height - area.height * 0.18))
    }

    private func resizePanel() {
        let shown = min(CGFloat(max(rows.count, 1)), Self.visibleRows)
        let margin = Metrics.PaletteField.outerMargin
        let height =
            margin + Self.fieldHeight + margin + Metrics.PaletteField.switcherHeight + margin
            + shown * rowHeight + margin
        var frame = panel.frame
        frame.origin.y += frame.height - height
        frame.size = NSSize(width: Self.width, height: height)
        panel.setFrame(frame, display: true)
        // A column wider than the list would push the right end of every row out of sight.
        panel.contentView?.layoutSubtreeIfNeeded()
        table.sizeLastColumnToFit()
    }

    private static func placeholder(for mode: PaletteMode) -> String {
        switch mode {
        case .clipboard: "Zwischenablage durchsuchen … (@Pasteboard filtert)"
        case .snippets: "Snippets durchsuchen …"
        case .templates: "Templates durchsuchen …"
        case .queue: "Warteschlange (⌥↑ ⌥↓ umordnen, ⌘⌫ entfernen)"
        }
    }

    private static func title(for mode: PaletteMode) -> String {
        switch mode {
        case .clipboard: "Zwischenablage"
        case .snippets: "Snippets"
        case .templates: "Templates"
        case .queue: "Warteschlange"
        }
    }

    private func setMode(_ mode: PaletteMode) {
        self.mode = mode
        field.placeholderString = Self.placeholder(for: mode)
        refreshSwitcher()
    }

    /// Shows one segment per available mode and highlights the active one.
    func refreshSwitcher() {
        switcherState = PaletteSwitcher(
            order: Self.modeOrder, active: mode, isAvailable: isModeAvailable)
        switcher.segmentCount = switcherState.segments.count
        for (index, available) in switcherState.segments.enumerated() {
            switcher.setLabel(Self.title(for: available), forSegment: index)
        }
        switcher.selectedSegment = switcherState.selectedIndex
    }

    @objc private func switcherClicked() {
        if let picked = switcherState.target(forClickedSegment: switcher.selectedSegment) {
            switchMode(to: picked)
        }
        // A click on the active segment must keep it highlighted.
        switcher.selectedSegment = switcherState.selectedIndex
        panel.makeFirstResponder(field)
    }

    /// Cycles clipboard history, snippets, templates and queue. The query stays, so the same words search the
    /// next source (the queue ignores it).
    private func switchMode() {
        let order = Self.modeOrder
        let start = order.firstIndex(of: mode) ?? 0
        let next = (1...order.count)
            .map { order[(start + $0) % order.count] }
            .first(where: isModeAvailable)
        switchMode(to: next ?? .clipboard)
    }

    /// Switches to `target` keeping the query, like Tab.
    private func switchMode(to target: PaletteMode) {
        setMode(target)
        reload(query: field.stringValue)
    }

    // MARK: - Searching

    /// Runs on the main thread: the query is a few milliseconds, and an answer that is always
    /// current means Return can never copy a row of an older query.
    private func reload(query: String, selecting index: Int = 0) {
        let now = Date()
        let source: any PaletteSource =
            switch mode {
            case .clipboard: clipboard
            case .snippets: snippets
            case .templates: templates
            case .queue: queueRows
            }
        do {
            rows = try source.rows(for: query, now: now)
        } catch {
            Self.logger.error("Search failed: \(String(describing: error), privacy: .public)")
            rows = []
        }
        if mode == .clipboard, query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let suggested = suggestedRows(now: now)
            let suggestedIDs = Set(suggested.map(\.contentID))
            rows = suggested + rows.filter { !suggestedIDs.contains($0.contentID) }
        }
        imagePreview.hide()
        table.reloadData()
        if !rows.isEmpty {
            table.selectRowIndexes([min(index, rows.count - 1)], byExtendingSelection: false)
        }
        if panel.isVisible { resizePanel() }
    }

    /// The entries to paste next, shown above the list when the palette opens. A failure only
    /// costs the suggestions, never the list.
    private func suggestedRows(now: Date) -> [PaletteRow] {
        guard let suggestions else { return [] }
        do {
            return try suggestions.rows(targetBundleID: pasteTarget?.bundleID, now: now)
        } catch {
            Self.logger.error(
                "Suggestions failed: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        reload(query: field.stringValue)
    }

    // MARK: - Keyboard

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy selector: Selector
    ) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1)
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1)
        case #selector(NSResponder.insertNewline(_:)): chooseSelected()
        case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)): chooseFilter()
        case #selector(NSResponder.cancelOperation(_:)): hide()
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            switchMode()
        default: return false
        }
        return true
    }

    private func moveSelection(by offset: Int) {
        guard !rows.isEmpty else { return }
        let next = min(max(table.selectedRow + offset, 0), rows.count - 1)
        table.selectRowIndexes([next], byExtendingSelection: false)
        table.scrollRowToVisible(next)
    }

    /// Pastes the selected row, run through `filter` when given (a built-in or a custom one).
    /// A custom filter that would grow the text beyond its cap pastes nothing and says so; the
    /// palette stays open.
    private func chooseSelected(
        filter: ((String) throws -> String)? = nil, remember: LastFilter? = nil
    ) {
        let index = table.selectedRow
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        let target = pasteTarget
        let restorePrevious = pasteControl.restoresClipboard
        let loggedID = mode == .clipboard ? rows[index].contentID : nil
        if row.isImage {
            // An image row's text is only its label, so the stored image is pasted instead. The
            // palette stays open when the image cannot be read.
            guard let image = storedImage(of: row) else { return }
            hide()
            paste(.image(image), into: target, restorePrevious: restorePrevious, loggedID: loggedID)
            return
        }
        let text: String
        do {
            text = try filter?(row.text) ?? row.text
        } catch {
            notice.show(
                error as? CustomFilterError == .inputTooLarge
                    ? "Filter abgebrochen: Der Text ist zu gross (über 4 MB)."
                    : "Filter abgebrochen: Ergebnis zu gross.")
            return
        }
        if let remember { rememberFilter(remember) }
        let isTemplate = mode == .templates
        hide()
        guard isTemplate else {
            paste(
                pastedContent(of: row, text: text, filter: filter), into: target,
                restorePrevious: restorePrevious, loggedID: loggedID)
            return
        }
        // The palette is gone; the form opens on the next turn of the run loop. Cancelling the
        // form pastes nothing and leaves the clipboard alone.
        DispatchQueue.main.async { [weak self] in
            let fields = TemplateParser.fields(of: row.text)
            var values: [String: String] = [:]
            if !fields.isEmpty {
                guard
                    let filled = TemplateFormController.ask(templateName: row.title, fields: fields)
                else { return }
                values = filled
            }
            self?.paste(
                .text(TemplateParser.render(row.text, values: values)), into: target,
                restorePrevious: restorePrevious)
        }
    }

    /// The text of a clipboard history row with the formatting it was copied with. Rows of the other modes
    /// carry ids of snippets, templates or queue places, which must never be looked up as
    /// entries, and a filter changes the text, so formatting would no longer match it.
    private func pastedContent(
        of row: PaletteRow, text: String, filter: ((String) throws -> String)?
    )
        -> PasteContent
    {
        guard mode == .clipboard, filter == nil else { return .text(text) }
        do {
            let flavours = try loadFlavours(row.contentID)
            return flavours.isEmpty ? .text(text) : .richText(text, flavours)
        } catch {
            Self.logger.error(
                "Reading the formatting failed: \(String(describing: error), privacy: .public)")
            return .text(text)
        }
    }

    /// Keeps the filter for the shortcut that pastes with the filter used last.
    private func rememberFilter(_ filter: LastFilter) {
        do {
            try lastFilter?.record(filter)
        } catch {
            Self.logger.error(
                "Saving the last filter failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// The image behind an image row, or nil after telling the user why there is none.
    private func storedImage(of row: PaletteRow) -> PasteboardImage? {
        do {
            if let image = try loadImage(row.contentID) { return image }
        } catch {
            Self.logger.error(
                "Reading the image failed: \(String(describing: error), privacy: .public)")
        }
        notice.show("Das Bild ist nicht mehr verfügbar.")
        return nil
    }

    /// `loggedID` is the clipboard history entry to record in the paste log for the suggestions, if any.
    private func paste(
        _ content: PasteContent, into target: PasteTarget?, restorePrevious: Bool,
        loggedID: Int64? = nil
    ) {
        Task { [pasteCoordinator, notice, suggestions] in
            let outcome = await pasteCoordinator.paste(
                content, into: target, restorePrevious: restorePrevious)
            if let message = Self.notice(for: outcome) { notice.show(message) }
            if outcome != .copyFailed, let loggedID {
                do {
                    try suggestions?.recordPaste(
                        contentID: loggedID, targetBundleID: target?.bundleID)
                } catch {
                    Self.logger.error(
                        "Logging the paste failed: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    /// Option+Return: lets the user pick a filter, then pastes the selected entry transformed.
    /// The entry itself is not changed.
    private func chooseFilter() {
        guard rows.indices.contains(table.selectedRow) else { return }
        guard mode != .templates else {
            notice.show("Filter gelten nicht für Templates.")
            return
        }
        guard !rows[table.selectedRow].isImage else {
            notice.show("Filter gelten nicht für Bilder.")
            return
        }
        let menu = NSMenu(title: "Einfügen mit Filter …")
        for filter in TextFilter.allCases {
            let item = NSMenuItem(
                title: filter.title, action: #selector(filterPicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = filter.rawValue
            menu.addItem(item)
        }
        let custom = customFilters().sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        if !custom.isEmpty { menu.addItem(.separator()) }
        for filter in custom {
            let title = filter.shortcut.map { "\(filter.name)  (\($0))" } ?? filter.name
            let item = NSMenuItem(
                title: title, action: #selector(customFilterPicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = filter.id.uuidString
            menu.addItem(item)
        }
        if custom.contains(where: { $0.shortcut != nil }) {
            menu.addItem(.separator())
            let item = NSMenuItem(
                title: "Kürzel eingeben …", action: #selector(filterShortcutRequested(_:)),
                keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        let row = table.rect(ofRow: table.selectedRow)
        menu.popUp(positioning: nil, at: NSPoint(x: row.minX, y: row.maxY), in: table)
    }

    @objc private func filterPicked(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let filter = TextFilter(rawValue: raw)
        else { return }
        chooseSelected(filter: { filter.apply(to: $0) }, remember: .builtIn(filter))
    }

    @objc private func customFilterPicked(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = UUID(uuidString: raw),
            let filter = customFilters().first(where: { $0.id == id })
        else { return }
        chooseSelected(filter: { try filter.apply(to: $0) }, remember: .custom(filter.id))
    }

    /// Asks for the shortcut of a custom filter and applies that filter. An unknown shortcut
    /// applies nothing and says so.
    @objc private func filterShortcutRequested(_ sender: NSMenuItem) {
        let alert = NSAlert()
        alert.messageText = "Filter-Kürzel eingeben"
        alert.informativeText = "Das Kürzel eines eigenen Filters (Gross-/Kleinschreibung egal)."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Anwenden")
        alert.addButton(withTitle: "Abbrechen")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let typed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        guard
            let filter = CustomFilterLibrary(filters: customFilters()).filter(forShortcut: typed)
        else {
            notice.show("Kein Filter mit dem Kürzel «\(typed)».")
            return
        }
        chooseSelected(filter: { try filter.apply(to: $0) }, remember: .custom(filter.id))
    }

    /// The front app, unless it is ClipKnot itself: pasting there would land in its own window.
    static func frontmostForeignTarget() -> PasteTarget? {
        guard let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        return PasteTarget(processID: app.processIdentifier, bundleID: app.bundleIdentifier)
    }

    /// The hint shown when an entry was not pasted; nil after a successful paste.
    static func notice(for outcome: PasteOutcome) -> String? {
        switch outcome {
        case .pasted: nil
        case .copiedOnly(.accessibilityMissing):
            "Nur kopiert – zum Einfügen Bedienungshilfen unter Einstellungen erlauben."
        case .copiedOnly(.noTargetApp): "Nur kopiert – keine andere App im Vordergrund."
        case .copiedOnly(.focusNotReturned):
            "Nur kopiert – die vorherige App ließ sich nicht aktivieren."
        case .copyFailed: "Kopieren fehlgeschlagen."
        }
    }

    /// Command+Delete in snippet mode; in clipboard history mode it stays a text edit of the query.
    private func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        // `isARepeat` is only valid for key events.
        guard event.type == .keyDown else { return false }
        switch PaletteQueueShortcut.decision(
            keyCode: Int(event.keyCode), modifiers: event.modifierFlags,
            isRepeat: event.isARepeat, inQueueView: mode == .queue)
        {
        case .notShortcut: break
        case .consume: return true
        case .addToQueue:
            addSelectedToQueue()
            return true
        case .moveUp:
            moveQueueEntry(by: -1)
            return true
        case .moveDown:
            moveQueueEntry(by: 1)
            return true
        case .removeFromQueue:
            removeQueueEntry()
            return true
        }
        switch PaletteDeleteShortcut.decision(
            keyCode: Int(event.keyCode), modifiers: event.modifierFlags,
            isRepeat: event.isARepeat, inSnippetMode: mode == .snippets)
        {
        case .notShortcut: return false
        case .consume: return true
        case .delete:
            deleteSelectedSnippet()
            return true
        }
    }

    /// Command+Return: the palette stays open, so several entries can be queued in a row.
    private func addSelectedToQueue() {
        let index = table.selectedRow
        guard rows.indices.contains(index) else { return }
        guard mode != .templates else {
            notice.show("Templates lassen sich nicht in die Warteschlange legen.")
            return
        }
        guard !rows[index].isImage else {
            notice.show("Bilder lassen sich nicht in die Warteschlange legen.")
            return
        }
        if queue.append(rows[index].text) {
            notice.show("In die Warteschlange gelegt (\(queue.count)).")
        } else {
            notice.show("Die Warteschlange ist voll (\(PasteQueue.maximumEntries) Einträge).")
        }
    }

    private func moveQueueEntry(by offset: Int) {
        guard let moved = queue.move(at: table.selectedRow, by: offset) else { return }
        reload(query: field.stringValue, selecting: moved)
        table.scrollRowToVisible(moved)
    }

    private func removeQueueEntry() {
        let index = table.selectedRow
        queue.remove(at: index)
        reload(query: field.stringValue, selecting: index)
    }

    private func deleteSelectedSnippet() {
        let index = table.selectedRow
        guard rows.indices.contains(index) else { return }
        do {
            try deleteSnippet(rows[index].contentID)
        } catch {
            Self.logger.error(
                "Deleting a snippet failed: \(String(describing: error), privacy: .public)")
        }
        reload(query: field.stringValue, selecting: index)
    }

    @objc private func rowClicked() {
        let clicked = table.clickedRow
        guard rows.indices.contains(clicked) else { return }
        table.selectRowIndexes([clicked], byExtendingSelection: false)
        chooseSelected()
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = PaletteRowView()
        view.isHovered = (tableView as? PaletteTableView)?.hoveredRow == row
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
        -> NSView?
    {
        let row = rows[row]
        let title = NSTextField(labelWithString: row.title)
        title.font = Typography.paletteTitle
        title.lineBreakMode = .byTruncatingTail
        let subtitle = NSTextField(labelWithString: row.subtitle)
        subtitle.font = Typography.caption
        subtitle.textColor = .secondaryLabelColor
        subtitle.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [title, subtitle])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Metrics.Space.xxs
        stack.edgeInsets = NSEdgeInsets(
            top: Metrics.Space.xs, left: Metrics.Space.xs, bottom: Metrics.Space.xs,
            right: Metrics.Space.s)
        let icon = leadingView(for: row, subtitle: subtitle)
        let line = NSStackView(views: [icon, stack])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = Metrics.Space.s
        line.edgeInsets = NSEdgeInsets(
            top: 0, left: Metrics.Space.s, bottom: 0, right: 0)
        return line
    }

    /// The type icon, or the colour swatch or image thumbnail of a colour or image entry. An image's
    /// pixel size is added to the subtitle once its thumbnail is made.
    private func leadingView(for row: PaletteRow, subtitle: NSTextField) -> NSView {
        guard row.preview != .none else {
            return Symbols.typeIcon(row.symbolName, named: row.typeName)
        }
        let side = Metrics.Pane.listPreview
        let view = PreviewIconView(maxPixel: Int(side) * 2)
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: side),
            view.heightAnchor.constraint(equalToConstant: side),
        ])
        let base = row.subtitle
        view.show(row.preview, contentID: row.contentID, loadImage: loadImage) { size in
            subtitle.stringValue = base + " · " + size.label
        }
        view.toolTip = row.typeName
        return view
    }
}
