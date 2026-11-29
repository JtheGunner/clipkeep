import AppKit
import ClipKnotCore
import SwiftUI

/// The coloured text of the snippet detail view. It only styles: the characters of the result
/// equal `text` exactly, so what is shown is what gets copied.
enum SnippetHighlightedText {
    static func attributedString(for text: String, language: SnippetLanguage) -> AttributedString {
        var result = AttributedString(text)
        let length = (text as NSString).length
        for token in SnippetHighlighter.tokens(in: text, language: language)
        where NSMaxRange(token.range) <= length {
            guard let range = Range(token.range, in: result) else { continue }
            result[range].foregroundColor = color(for: token.kind)
        }
        return result
    }

    static func color(for kind: SnippetTokenKind) -> Color {
        switch kind {
        case .keyword: dynamic(light: (0.68, 0.14, 0.60), dark: (0.99, 0.37, 0.64))
        case .string: dynamic(light: (0.77, 0.10, 0.09), dark: (0.99, 0.42, 0.36))
        case .number: dynamic(light: (0.11, 0.00, 0.81), dark: (0.82, 0.75, 0.40))
        case .comment: dynamic(light: (0.42, 0.47, 0.52), dark: (0.50, 0.55, 0.60))
        case .op: dynamic(light: (0.25, 0.30, 0.35), dark: (0.80, 0.82, 0.85))
        case .variable: dynamic(light: (0.04, 0.38, 0.58), dark: (0.40, 0.72, 0.90))
        case .key: dynamic(light: (0.20, 0.31, 0.60), dark: (0.55, 0.70, 1.00))
        case .punctuation: dynamic(light: (0.40, 0.40, 0.40), dark: (0.65, 0.65, 0.65))
        }
    }

    /// A colour that follows the appearance of the view it is drawn in.
    private static func dynamic(
        light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                let rgb = isDark ? dark : light
                return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
            })
    }
}
