import Foundation

/// What a template field asks for.
public enum TemplateFieldKind: Sendable, Equatable {
    /// Free text typed by the user.
    case text
    /// One of a fixed list of options.
    case choice([String])
    /// A date picked by the user.
    case date
    /// The text currently on the clipboard.
    case clipboard
}

/// One field of a template. Fields with the same name are asked once.
public struct TemplateField: Sendable, Equatable {
    public let name: String
    public let kind: TemplateFieldKind

    public init(name: String, kind: TemplateFieldKind) {
        self.name = name
        self.kind = kind
    }
}

/// A piece of a parsed template: text that is kept as it is, or a field placeholder. A
/// placeholder keeps its raw source, so a field without a value can be left as written.
public enum TemplateToken: Sendable, Equatable {
    case literal(String)
    case placeholder(TemplateField, raw: String)
}

/// Reads the double-brace fields of a template and fills them in.
///
/// Syntax: `{{name}}` is free text, `{{name:text}}` the same, `{{name:date}}` a date,
/// `{{name:clipboard}}` the clipboard text and `{{name:choice:a|b|c}}` one of the options. The
/// bare names `{{date}}` and `{{clipboard}}` are a date and the clipboard text. Anything that
/// does not parse as a field (an unclosed `{{`, an empty or unknown field, a choice without
/// options) stays literal text, and so do braces around a field: `{{{name}}}` is a field
/// between two literal braces.
public enum TemplateParser {
    public static func tokens(of template: String) -> [TemplateToken] {
        let characters = Array(template)
        var tokens: [TemplateToken] = []
        var literal = ""
        var index = 0
        while index < characters.count {
            if let (field, end) = field(in: characters, at: index) {
                if !literal.isEmpty { tokens.append(.literal(literal)) }
                literal = ""
                tokens.append(.placeholder(field, raw: String(characters[index..<end])))
                index = end
            } else {
                literal.append(characters[index])
                index += 1
            }
        }
        if !literal.isEmpty { tokens.append(.literal(literal)) }
        return tokens
    }

    /// The distinct fields in order of first appearance. When a name is used with different
    /// kinds, the first use decides.
    public static func fields(of template: String) -> [TemplateField] {
        var seen = Set<String>()
        var result: [TemplateField] = []
        for case .placeholder(let field, _) in tokens(of: template)
        where seen.insert(field.name).inserted {
            result.append(field)
        }
        return result
    }

    /// Replaces every field by its value. A field without a value stays as written.
    /// Values are inserted as they are and never parsed again.
    public static func render(_ template: String, values: [String: String]) -> String {
        tokens(of: template).map { token in
            switch token {
            case .literal(let text): text
            case .placeholder(let field, let raw): values[field.name] ?? raw
            }
        }.joined()
    }

    /// The field starting at `start` and the index after its closing braces.
    private static func field(in characters: [Character], at start: Int) -> (
        TemplateField, Int
    )? {
        guard start + 1 < characters.count, characters[start] == "{", characters[start + 1] == "{"
        else { return nil }
        let bodyStart = start + 2
        var cursor = bodyStart
        while cursor + 1 < characters.count {
            if characters[cursor] == "}" && characters[cursor + 1] == "}" { break }
            cursor += 1
        }
        guard cursor + 1 < characters.count else { return nil }
        let body = String(characters[bodyStart..<cursor])
        // A brace inside means the real field starts later ("{{{name}}}"), or there is none.
        guard !body.contains("{"), !body.contains("}"), let field = parseField(body)
        else { return nil }
        return (field, cursor + 2)
    }

    private static func parseField(_ body: String) -> TemplateField? {
        let parts = body.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let name = parts.first, !name.isEmpty, !name.contains("|") else { return nil }
        switch parts.count {
        case 1:
            switch name.lowercased() {
            case "date": return TemplateField(name: name, kind: .date)
            case "clipboard": return TemplateField(name: name, kind: .clipboard)
            default: return TemplateField(name: name, kind: .text)
            }
        case 2:
            switch parts[1].lowercased() {
            case "text": return TemplateField(name: name, kind: .text)
            case "date": return TemplateField(name: name, kind: .date)
            case "clipboard": return TemplateField(name: name, kind: .clipboard)
            default: return nil
            }
        default:
            guard parts[1].lowercased() == "choice" else { return nil }
            let options = parts[2].split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard !options.contains(where: \.isEmpty) else { return nil }
            return TemplateField(name: name, kind: .choice(options))
        }
    }
}

/// How a picked date is written into a template.
public enum TemplateDateFormat {
    public static func string(from date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_CH")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter.string(from: date)
    }
}
