import ClipKnotCore
import Foundation
import Observation

/// The values typed into the form that asks for a template's fields before it is pasted.
@MainActor @Observable
public final class TemplateFillModel {
    /// One field and what it currently holds. Text, clipboard and choice fields use `text`, date
    /// fields use `date`.
    public struct Entry: Identifiable {
        public let field: TemplateField
        public var text: String
        public var date: Date
        public var id: String { field.name }
    }

    public var entries: [Entry]

    public init(fields: [TemplateField], clipboard: String, today: Date = Date()) {
        entries = fields.map { field in
            let text: String
            switch field.kind {
            case .text, .date: text = ""
            case .clipboard: text = clipboard
            case .choice(let options): text = options.first ?? ""
            }
            return Entry(field: field, text: text, date: today)
        }
    }

    /// The filled values by field name.
    public func result() -> [String: String] {
        Dictionary(
            entries.map { entry in
                switch entry.field.kind {
                case .date: (entry.field.name, TemplateDateFormat.string(from: entry.date))
                default: (entry.field.name, entry.text)
                }
            }, uniquingKeysWith: { first, _ in first })
    }
}
