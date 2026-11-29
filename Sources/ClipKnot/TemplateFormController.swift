import AppKit
import ClipKnotCore
import ClipKnotUI
import SwiftUI

/// The form that asks for the fields of a template before it is pasted. Return confirms, Escape
/// and "Abbrechen" cancel, Tab moves between the fields.
@MainActor
enum TemplateFormController {
    /// The text on the clipboard, unless it is marked concealed or transient or looks like a
    /// secret: a template must not quietly show a copied password in a form field.
    static func clipboardText() -> String {
        OwnCopyWriter.shareableText() ?? ""
    }

    /// Shows the form and returns the filled values by field name, or nil when cancelled.
    static func ask(templateName: String, fields: [TemplateField]) -> [String: String]? {
        let alert = NSAlert()
        alert.messageText = templateName
        alert.informativeText = "Felder ausfüllen"
        alert.addButton(withTitle: "Einfügen")
        alert.addButton(withTitle: "Abbrechen")

        let model = TemplateFillModel(fields: fields, clipboard: clipboardText())
        let form = NSHostingView(rootView: TemplateFillView(model: model))
        form.setFrameSize(form.fittingSize)
        alert.accessoryView = form

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return model.result()
    }
}
