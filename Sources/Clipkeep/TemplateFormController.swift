import AppKit
import ClipkeepCore

/// The form that asks for the fields of a template before it is pasted. Return confirms, Escape
/// and "Abbrechen" cancel, Tab moves between the fields.
@MainActor
enum TemplateFormController {
    /// The text on the clipboard, unless it looks like a secret: a template must not quietly
    /// show a copied password in a form field.
    static func clipboardText(
        pasteboard: NSPasteboard = .general, detector: SecretDetector = SecretDetector()
    ) -> String {
        guard let text = pasteboard.string(forType: .string),
            !detector.containsSecret(in: text)
        else { return "" }
        return text
    }

    /// Shows the form and returns the filled values by field name, or nil when cancelled.
    static func ask(templateName: String, fields: [TemplateField]) -> [String: String]? {
        let alert = NSAlert()
        alert.messageText = templateName
        alert.informativeText = "Felder ausfüllen"
        alert.addButton(withTitle: "Einfügen")
        alert.addButton(withTitle: "Abbrechen")

        let clipboard = clipboardText()
        let inputs = fields.map { Input(field: $0, clipboard: clipboard) }
        let grid = NSGridView(
            views: inputs.map { [label($0.field.name), $0.control] })
        grid.columnSpacing = Metrics.Space.s
        grid.rowSpacing = Metrics.Space.s
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).width = 280
        grid.setFrameSize(grid.fittingSize)
        alert.accessoryView = grid

        for (current, next) in zip(inputs, inputs.dropFirst()) {
            current.control.nextKeyView = next.control
        }
        alert.window.initialFirstResponder = inputs.first?.control
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return Dictionary(
            inputs.map { ($0.field.name, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    private static func label(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        return label
    }

    /// One field's control and how to read its value.
    @MainActor
    private struct Input {
        let field: TemplateField
        let control: NSControl

        init(field: TemplateField, clipboard: String) {
            self.field = field
            switch field.kind {
            case .text:
                control = NSTextField(string: "")
            case .clipboard:
                control = NSTextField(string: clipboard)
            case .choice(let options):
                let popup = NSPopUpButton(frame: .zero, pullsDown: false)
                popup.addItems(withTitles: options)
                control = popup
            case .date:
                let picker = NSDatePicker()
                picker.datePickerStyle = .textFieldAndStepper
                picker.datePickerElements = .yearMonthDay
                picker.dateValue = Date()
                control = picker
            }
            control.setAccessibilityLabel(field.name)
        }

        var value: String {
            switch control {
            case let picker as NSDatePicker: TemplateDateFormat.string(from: picker.dateValue)
            case let popup as NSPopUpButton: popup.titleOfSelectedItem ?? ""
            default: control.stringValue
            }
        }
    }
}
