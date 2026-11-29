import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@Suite struct SnippetHighlightedTextTests {
    @Test(arguments: [
        (SnippetLanguage.shell, "grep -rn \"foo\" $HOME # note"),
        (.sql, "SELECT id, 'a' FROM t WHERE n > 3; -- fertig"),
        (.yaml, "name: demo\ncount: 3 # kommentar"),
        (.shell, "echo \"ünïcode 🙂\" | wc -l"),
    ])
    func stylingNeverChangesTheCharacters(language: SnippetLanguage, text: String) {
        let styled = SnippetHighlightedText.attributedString(for: text, language: language)
        #expect(String(styled.characters) == text)
    }

    @Test func tokensGetAColour() {
        let styled = SnippetHighlightedText.attributedString(
            for: "SELECT 1;", language: .sql)
        #expect(styled.runs.contains { $0.foregroundColor != nil })
    }

    @Test func emptyTextStaysEmpty() {
        #expect(
            SnippetHighlightedText.attributedString(for: "", language: .shell).characters.isEmpty)
    }
}
