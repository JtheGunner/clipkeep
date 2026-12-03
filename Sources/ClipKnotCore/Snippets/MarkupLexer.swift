/// The HTML and XML lexer: comments, declarations, tags with their attributes and entities.
/// Text content stays untokenised, as do the scripts and styles inside HTML.
struct MarkupLexer {
    private static let commentOpen = Array("<!--".utf16)
    private static let commentClose = Array("-->".utf16)
    private static let dataOpen = Array("<![CDATA[".utf16)
    private static let dataClose = Array("]]>".utf16)
    private static let rawTextElements = ["script", "style"]
    private static let longestEntity = 32

    private let units: [UInt16]
    private let hasRawTextElements: Bool
    private var sink = TokenSink()

    init(_ units: [UInt16], hasRawTextElements: Bool) {
        self.units = units
        self.hasRawTextElements = hasRawTextElements
    }

    mutating func run() -> [SnippetToken] {
        var index = 0
        while index < units.count {
            // Always move forward, whatever the step returned.
            index = max(step(at: index), index + 1)
        }
        return sink.tokens
    }

    private mutating func step(at index: Int) -> Int {
        if units[index] == Char.ampersand { return entity(at: index) }
        guard units[index] == Char.lessThan else { return index + 1 }
        if units.matches(Self.commentOpen, at: index) {
            return enclosed(.comment, index, Self.commentOpen, Self.commentClose)
        }
        if units.matches(Self.dataOpen, at: index) {
            return enclosed(.string, index, Self.dataOpen, Self.dataClose)
        }
        guard index + 1 < units.count else { return index + 1 }
        if units[index + 1] == 33 {
            return enclosed(.keyword, index, [Char.lessThan, 33], [Char.greaterThan])
        }
        var name = index + 1
        if units[name] == Char.slash || units[name] == Char.question { name += 1 }
        guard name < units.count, Char.isWordUnit(units[name]) else { return index + 1 }
        return tag(from: index, name: name)
    }

    /// A construct that runs to its closing sequence, or to the end of the text without one.
    private mutating func enclosed(
        _ kind: SnippetTokenKind, _ start: Int, _ open: [UInt16], _ close: [UInt16]
    ) -> Int {
        let found = units.firstIndex(of: close, from: start + open.count)
        let end = found.map { $0 + close.count } ?? units.count
        sink.add(kind, start, end)
        return end
    }

    private mutating func entity(at start: Int) -> Int {
        var position = start + 1
        while position < min(units.count, start + Self.longestEntity),
            Char.isWordUnit(units[position]) || units[position] == Char.hash
        {
            position += 1
        }
        guard position > start + 1, position < units.count, units[position] == Char.semicolon
        else { return start + 1 }
        sink.add(.variable, start, position + 1)
        return position + 1
    }

    private func isNameEnd(_ unit: UInt16) -> Bool {
        Char.isBlank(unit) || Char.isLineBreak(unit) || unit == Char.lessThan
            || unit == Char.greaterThan || unit == Char.slash || unit == Char.equals
            || unit == Char.doubleQuote || unit == Char.singleQuote || unit == Char.question
    }

    private func endOfName(from start: Int) -> Int {
        var end = start
        while end < units.count, !isNameEnd(units[end]) { end += 1 }
        return end
    }

    private mutating func tag(from start: Int, name: Int) -> Int {
        sink.add(.punctuation, start, name)
        let nameEnd = endOfName(from: name)
        sink.add(.keyword, name, nameEnd)
        var index = nameEnd
        while index < units.count {
            let unit = units[index]
            if unit == Char.greaterThan {
                sink.add(.punctuation, index, index + 1)
                let opens = name == start + 1 && units[index - 1] != Char.slash
                return opens ? endOfContent(after: index + 1, name, nameEnd) : index + 1
            }
            // The tag was never closed and the next one begins.
            if unit == Char.lessThan { return index }
            if Char.isBlank(unit) || Char.isLineBreak(unit) {
                index += 1
            } else if unit == Char.slash || unit == Char.question {
                sink.add(.punctuation, index, index + 1)
                index += 1
            } else if unit == Char.equals {
                sink.add(.op, index, index + 1)
                index = attributeValue(from: index + 1)
            } else if unit == Char.doubleQuote || unit == Char.singleQuote {
                index = quoted(at: index)
            } else {
                let end = endOfName(from: index)
                sink.add(.key, index, end)
                index = end
            }
        }
        return index
    }

    private mutating func quoted(at start: Int) -> Int {
        let end = units.endOfQuote(from: start, limit: units.count, escapes: false)
        sink.add(.string, start, end)
        return end
    }

    private mutating func attributeValue(from start: Int) -> Int {
        var index = start
        while index < units.count, Char.isBlank(units[index]) || Char.isLineBreak(units[index]) {
            index += 1
        }
        guard index < units.count else { return index }
        if units[index] == Char.doubleQuote || units[index] == Char.singleQuote {
            return quoted(at: index)
        }
        var end = index
        while end < units.count, !Char.isBlank(units[end]), !Char.isLineBreak(units[end]),
            units[end] != Char.greaterThan, units[end] != Char.lessThan
        {
            end += 1
        }
        sink.add(.string, index, end)
        return end
    }

    /// Where lexing goes on after an opening tag: past the content of a script or style, which is
    /// not markup, else right there.
    private func endOfContent(after start: Int, _ name: Int, _ nameEnd: Int) -> Int {
        guard hasRawTextElements else { return start }
        let element = String(decoding: units[name..<nameEnd], as: UTF16.self).lowercased()
        guard Self.rawTextElements.contains(element) else { return start }
        let closing = Array("</\(element)".utf16)
        var position = start
        while position + closing.count <= units.count {
            if units[position] == Char.lessThan, isClosingTag(closing, at: position) {
                return position
            }
            position += 1
        }
        return units.count
    }

    /// `closing` in any letter case; it is lower-case ASCII.
    private func isClosingTag(_ closing: [UInt16], at start: Int) -> Bool {
        for (offset, expected) in closing.enumerated() {
            var unit = units[start + offset]
            if unit >= 65 && unit <= 90 { unit += 32 }
            if unit != expected { return false }
        }
        return true
    }
}
