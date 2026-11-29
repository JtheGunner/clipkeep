import Foundation

/// A built-in text transformation applied to an entry while it is pasted. Filters are pure
/// functions of the text; the clipboard history entry is never touched. Custom filters are meant to be
/// chains of these, so there is no scripting.
public enum TextFilter: String, CaseIterable, Sendable {
    case lowercase
    case uppercase
    case titleCase
    case plainText
    case urlEncode
    case urlDecode
    case listAsHTML
    case paragraphTag
    case trimWhitespace

    /// The name shown in the palette.
    public var title: String {
        switch self {
        case .lowercase: "Kleinbuchstaben"
        case .uppercase: "Grossbuchstaben"
        case .titleCase: "Titelschreibweise"
        case .plainText: "Plain Text"
        case .urlEncode: "URL kodieren"
        case .urlDecode: "URL dekodieren"
        case .listAsHTML: "Liste als HTML"
        case .paragraphTag: "Absatz-Tag"
        case .trimWhitespace: "Leerzeichen trimmen"
        }
    }

    public func apply(to text: String) -> String {
        switch self {
        case .lowercase: text.lowercased()
        case .uppercase: text.uppercased()
        case .titleCase: Self.titleCased(text)
        case .plainText: Self.plain(text)
        case .urlEncode: Self.urlEncoded(text)
        case .urlDecode: text.removingPercentEncoding ?? text
        case .listAsHTML: Self.htmlList(text)
        case .paragraphTag: Self.htmlParagraphs(text)
        case .trimWhitespace: text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    // MARK: - Implementations

    /// First letter of every whitespace-separated word upper case, the rest lower case.
    private static func titleCased(_ text: String) -> String {
        var result = ""
        var atWordStart = true
        for character in text {
            if character.isWhitespace {
                atWordStart = true
                result.append(character)
            } else if atWordStart {
                result.append(contentsOf: String(character).uppercased())
                atWordStart = false
            } else {
                result.append(contentsOf: String(character).lowercased())
            }
        }
        return result
    }

    private static let unreservedURLCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func urlEncoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreservedURLCharacters) ?? text
    }

    private static let htmlEntities: [(entity: String, character: String)] = [
        ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "),
        ("&amp;", "&"),
    ]

    /// Removes HTML tags, decodes the common entities and unifies line endings. `&amp;` is
    /// decoded last so `&amp;lt;` becomes `&lt;` and not `<`.
    private static func plain(_ text: String) -> String {
        var result = unifiedLineEndings(text)
        result = result.replacingOccurrences(
            of: "<[A-Za-z/!][^>]*>", with: "", options: .regularExpression)
        for (entity, character) in htmlEntities {
            result = result.replacingOccurrences(of: entity, with: character)
        }
        return result
    }

    private static func escapedHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func unifiedLineEndings(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func lines(_ text: String) -> [String] {
        unifiedLineEndings(text).split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }

    /// One `<li>` per non-empty line; a leading bullet or number is dropped.
    private static func htmlList(_ text: String) -> String {
        let items =
            lines(text)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map {
                $0.replacingOccurrences(
                    of: #"^([-*•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
            }
            .filter { !$0.isEmpty }
        guard !items.isEmpty else { return "" }
        return "<ul>\n" + items.map { "  <li>\(escapedHTML($0))</li>" }.joined(separator: "\n")
            + "\n</ul>"
    }

    /// One `<p>` per block separated by blank lines; single line breaks become `<br>`.
    private static func htmlParagraphs(_ text: String) -> String {
        var paragraphs: [[String]] = []
        var current: [String] = []
        for line in lines(text) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !current.isEmpty { paragraphs.append(current) }
                current = []
            } else {
                current.append(trimmed)
            }
        }
        if !current.isEmpty { paragraphs.append(current) }
        return paragraphs.map { "<p>" + $0.map(escapedHTML).joined(separator: "<br>") + "</p>" }
            .joined(separator: "\n")
    }
}

/// Filters applied one after the other, each to the result of the one before.
public struct FilterChain: Equatable, Sendable {
    public let filters: [TextFilter]

    public init(_ filters: [TextFilter]) {
        self.filters = filters
    }

    public func apply(to text: String) -> String {
        filters.reduce(text) { $1.apply(to: $0) }
    }
}
