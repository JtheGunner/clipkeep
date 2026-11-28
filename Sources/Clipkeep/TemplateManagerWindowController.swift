import AppKit
import ClipkeepCore
import os

/// Creates, edits and deletes the global templates: a list on the left, name and text on the
/// right.
@MainActor
final class TemplateManagerWindowController: NSObject, NSWindowDelegate, NSTableViewDataSource,
    NSTableViewDelegate
{
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "templates")

    private let store: TemplateStore
    private let window: NSWindow
    private let table = NSTableView()
    private let nameField = NSTextField()
    private let bodyView = NSTextView()
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let newButton = NSButton(title: "Neu", target: nil, action: nil)
    private let saveButton = NSButton(title: "Speichern", target: nil, action: nil)
    private let deleteButton = NSButton(title: "Löschen", target: nil, action: nil)
    private var templates: [Template] = []
    /// The template being edited; nil while a new one is being written.
    private var editingID: Int64?

    init(store: TemplateStore) {
        self.store = store
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: true)
        super.init()
        build()
    }

    func show() {
        reload(selecting: editingID)
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func build() {
        window.title = "Templates"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("TemplateManager")

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.title = "Name"
        table.addTableColumn(column)
        table.headerView = nil
        table.dataSource = self
        table.delegate = self
        let listScroll = NSScrollView()
        listScroll.documentView = table
        listScroll.hasVerticalScroller = true
        listScroll.borderType = .bezelBorder
        listScroll.translatesAutoresizingMaskIntoConstraints = false
        listScroll.widthAnchor.constraint(equalToConstant: 220).isActive = true

        nameField.placeholderString = "Name"
        nameField.setAccessibilityLabel("Name")
        bodyView.isRichText = false
        bodyView.isAutomaticQuoteSubstitutionEnabled = false
        bodyView.isAutomaticDashSubstitutionEnabled = false
        bodyView.isAutomaticTextReplacementEnabled = false
        bodyView.isAutomaticSpellingCorrectionEnabled = false
        bodyView.font = Typography.mono
        bodyView.textContainerInset = Metrics.textInset
        bodyView.isVerticallyResizable = true
        bodyView.autoresizingMask = [.width]
        bodyView.setAccessibilityLabel("Text")
        let bodyScroll = NSScrollView()
        bodyScroll.documentView = bodyView
        bodyScroll.hasVerticalScroller = true
        bodyScroll.borderType = .bezelBorder

        let hint = NSTextField(
            wrappingLabelWithString:
                "Felder: {{name}} Freitext · {{name:date}} Datum · {{name:clipboard}} Zwischenablage · {{name:choice:a|b|c}} Auswahl"
        )
        hint.font = Typography.caption
        hint.textColor = .secondaryLabelColor
        messageLabel.font = Typography.caption
        messageLabel.textColor = .systemRed
        messageLabel.isHidden = true

        newButton.target = self
        newButton.action = #selector(newTemplate)
        saveButton.target = self
        saveButton.action = #selector(save)
        saveButton.keyEquivalent = "\r"
        deleteButton.target = self
        deleteButton.action = #selector(deleteTemplate)
        let spacer = NSView()
        let buttons = NSStackView(views: [newButton, spacer, deleteButton, saveButton])
        buttons.orientation = .horizontal
        buttons.spacing = Metrics.Space.s

        let editor = NSStackView(views: [nameField, bodyScroll, hint, messageLabel, buttons])
        editor.orientation = .vertical
        editor.alignment = .leading
        editor.spacing = Metrics.Space.s
        for view in [nameField, bodyScroll, hint, messageLabel, buttons] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: editor.widthAnchor).isActive = true
        }

        let content = NSStackView(views: [listScroll, editor])
        content.orientation = .horizontal
        content.alignment = .top
        content.spacing = Metrics.Space.m
        content.edgeInsets = NSEdgeInsets(
            top: Metrics.Space.m, left: Metrics.Space.m, bottom: Metrics.Space.m,
            right: Metrics.Space.m)
        listScroll.heightAnchor.constraint(
            equalTo: content.heightAnchor, constant: -2 * Metrics.Space.m
        )
        .isActive = true
        editor.heightAnchor.constraint(
            equalTo: content.heightAnchor, constant: -2 * Metrics.Space.m
        )
        .isActive = true
        window.contentView = content
        window.contentMinSize = NSSize(width: 560, height: 320)
    }

    // MARK: - Data

    private func reload(selecting id: Int64?) {
        do {
            templates = try store.list()
        } catch {
            Self.logger.error(
                "Loading templates failed: \(String(describing: error), privacy: .public)")
            templates = []
            show(error: "Die Templates konnten nicht geladen werden.")
        }
        table.reloadData()
        if let id, let index = templates.firstIndex(where: { $0.id == id }) {
            table.selectRowIndexes([index], byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
            startNew()
        }
    }

    private func startNew() {
        editingID = nil
        nameField.stringValue = ""
        bodyView.string = ""
        deleteButton.isEnabled = false
        messageLabel.isHidden = true
    }

    private func show(error: String) {
        messageLabel.stringValue = error
        messageLabel.isHidden = false
    }

    @objc private func newTemplate() {
        table.deselectAll(nil)
        startNew()
        window.makeFirstResponder(nameField)
    }

    @objc private func save() {
        let name = nameField.stringValue
        let body = bodyView.string
        do {
            let saved: Template
            if let editingID {
                saved = try store.update(id: editingID, name: name, body: body)
            } else {
                saved = try store.add(name: name, body: body)
            }
            editingID = saved.id
            reload(selecting: saved.id)
        } catch let error as TemplateError {
            show(error: Self.message(for: error))
        } catch {
            Self.logger.error(
                "Saving a template failed: \(String(describing: error), privacy: .public)")
            show(error: "Das Template konnte nicht gespeichert werden.")
        }
    }

    @objc private func deleteTemplate() {
        guard let editingID else { return }
        let alert = NSAlert()
        alert.messageText = "Template löschen?"
        alert.informativeText = "„\(nameField.stringValue)“ wird unwiderruflich gelöscht."
        alert.addButton(withTitle: "Löschen")
        alert.addButton(withTitle: "Abbrechen")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try store.delete(id: editingID)
        } catch {
            Self.logger.error(
                "Deleting a template failed: \(String(describing: error), privacy: .public)")
            show(error: "Das Template konnte nicht gelöscht werden.")
            return
        }
        reload(selecting: nil)
    }

    private static func message(for error: TemplateError) -> String {
        switch error {
        case .emptyName: "Der Name ist leer."
        case .nameTooLong: "Der Name ist zu lang."
        case .emptyBody: "Der Text ist leer."
        case .bodyTooLong: "Der Text ist zu lang."
        case .notFound: "Das Template existiert nicht mehr."
        }
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { templates.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
        -> NSView?
    {
        let label = NSTextField(labelWithString: templates[row].name)
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let index = table.selectedRow
        guard templates.indices.contains(index) else { return }
        let template = templates[index]
        editingID = template.id
        nameField.stringValue = template.name
        bodyView.string = template.body
        deleteButton.isEnabled = true
        messageLabel.isHidden = true
    }
}
