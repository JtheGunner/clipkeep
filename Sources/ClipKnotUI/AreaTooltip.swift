import SwiftUI

/// The text of the tooltips of the area tables. A cell may be cut off, so its tooltip shows the
/// text as it is stored, with its line breaks and indentation, up to a limit that keeps the
/// tooltip on the screen.
///
/// Build it only from what the list already shows or holds, such as the stored entry text. The
/// placeholder of a secret is that text; the secret itself must never reach a tooltip.
enum AreaTooltip {
    static let maximumLines = 20
    static let maximumCharacters = 1_000
    /// Marks a text that was cut.
    static let ellipsis = "…"

    /// The text cut to the first `maximumLines` lines and `maximumCharacters` characters.
    static func limited(_ text: String) -> String {
        let head = text.prefix(maximumCharacters)
        let lineBreaks = head.indices.lazy.filter { head[$0].isNewline }
        let end = lineBreaks.dropFirst(maximumLines - 1).first ?? head.endIndex
        let shown = String(text[..<end])
        // Line breaks at the very end are no content, so dropping them is not marked.
        return text[end...].allSatisfy(\.isNewline) ? shown : shown + ellipsis
    }

    /// The tooltip of a first column: the full text, or the title when there is no more than
    /// that, then the secondary line when it is given. The limit applies to the text only, so
    /// the secondary line always shows.
    static func primary(title: String, fullText: String?, subline: String?) -> String {
        let text = [fullText, title].compactMap { $0 }.first { !isBlank($0) } ?? title
        guard let subline, !isBlank(subline) else { return limited(text) }
        return "\(limited(text))\n\n\(subline)"
    }

    private static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }
}

extension View {
    /// Shows the limited text as a tooltip; nil leaves the view without one of its own.
    @ViewBuilder func areaTooltip(_ text: String?) -> some View {
        if let text {
            help(AreaTooltip.limited(text))
        } else {
            self
        }
    }
}
