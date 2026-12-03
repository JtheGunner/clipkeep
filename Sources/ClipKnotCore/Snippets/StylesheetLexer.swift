/// The CSS and SCSS lexer. What stands before a `{` is a selector, anything else a declaration:
/// its property is a key and what follows the colon a value.
struct StylesheetLexer {
    private static let commentOpen = Array("/*".utf16)
    private static let commentClose = Array("*/".utf16)
    private static let percent: UInt16 = 37
    private static let important = Array("!important".utf16)

    private let units: [UInt16]
    private let allowsLineComments: Bool
    private var sink = TokenSink()
    private var isInValue = false

    init(_ units: [UInt16], allowsLineComments: Bool) {
        self.units = units
        self.allowsLineComments = allowsLineComments
    }

    mutating func run() -> [SnippetToken] {
        let selectors = selectorPositions()
        var index = 0
        while index < units.count {
            // Always move forward, whatever the step returned.
            index = max(step(at: index, inSelector: selectors[index]), index + 1)
        }
        return sink.tokens
    }

    /// For every position, whether the next `{`, `}` or `;` is a `{`. One pass from the end, so
    /// no position has to look ahead on its own.
    private func selectorPositions() -> [Bool] {
        var result = [Bool](repeating: false, count: units.count)
        var opensBlock = false
        for index in units.indices.reversed() {
            let unit = units[index]
            if unit == Char.openBrace {
                opensBlock = true
            } else if unit == Char.closeBrace || unit == Char.semicolon {
                opensBlock = false
            }
            result[index] = opensBlock
        }
        return result
    }

    private mutating func step(at index: Int, inSelector: Bool) -> Int {
        let unit = units[index]
        if Char.isBlank(unit) || Char.isLineBreak(unit) { return index + 1 }
        if let end = comment(at: index) { return end }
        switch unit {
        case Char.doubleQuote, Char.singleQuote:
            return string(at: index)
        case Char.openBrace, Char.closeBrace, Char.semicolon:
            isInValue = false
            sink.add(.punctuation, index, index + 1)
            return index + 1
        case Char.at:
            return prefixedName(at: index, as: .keyword)
        case Char.dollar:
            return prefixedName(at: index, as: .variable)
        default:
            if unit == Char.minus, index + 1 < units.count, units[index + 1] == Char.minus {
                return prefixedName(at: index, as: .variable)
            }
            return inSelector ? selector(at: index) : declaration(at: index)
        }
    }

    private mutating func comment(at index: Int) -> Int? {
        if units.matches(Self.commentOpen, at: index) {
            let found = units.firstIndex(of: Self.commentClose, from: index + 2)
            let end = found.map { $0 + 2 } ?? units.count
            sink.add(.comment, index, end)
            return end
        }
        // The `//` of an unquoted URL follows a colon and is no comment.
        guard allowsLineComments, units[index] == Char.slash, index + 1 < units.count,
            units[index + 1] == Char.slash, index == 0 || units[index - 1] != Char.colon
        else { return nil }
        let end = units.endOfLine(from: index)
        sink.add(.comment, index, end)
        return end
    }

    /// A string ends with its line. The line end is not searched for first: that would cost the
    /// rest of a minified line once per string.
    private mutating func string(at start: Int) -> Int {
        let quote = units[start]
        var end = start + 1
        while end < units.count, !Char.isLineBreak(units[end]) {
            if units[end] == quote {
                end += 1
                break
            }
            let escapes =
                units[end] == Char.backslash && end + 1 < units.count
                && !Char.isLineBreak(units[end + 1])
            end += escapes ? 2 : 1
        }
        sink.add(.string, start, end)
        return end
    }

    private func isNameUnit(_ unit: UInt16) -> Bool {
        Char.isWordUnit(unit) || unit == Char.minus
    }

    private func endOfName(from start: Int) -> Int {
        var end = start
        while end < units.count, isNameUnit(units[end]) { end += 1 }
        return end
    }

    private mutating func prefixedName(at start: Int, as kind: SnippetTokenKind) -> Int {
        let end = endOfName(from: start + 1)
        if end > start + 1 { sink.add(kind, start, end) }
        return end
    }

    private mutating func selector(at index: Int) -> Int {
        let unit = units[index]
        if unit == Char.dot || unit == Char.hash {
            return prefixedName(at: index, as: .variable)
        }
        if Char.isDigit(unit) { return endOfName(from: index) }
        guard isNameUnit(unit) else {
            sink.add(.punctuation, index, index + 1)
            return index + 1
        }
        let end = endOfName(from: index)
        sink.add(.keyword, index, end)
        return end
    }

    private mutating func declaration(at index: Int) -> Int {
        let unit = units[index]
        if unit == Char.colon {
            isInValue = true
            sink.add(.punctuation, index, index + 1)
            return index + 1
        }
        if isInValue { return value(at: index) }
        guard isNameUnit(unit) else { return index + 1 }
        let end = endOfName(from: index)
        var colon = end
        while colon < units.count, Char.isBlank(units[colon]) { colon += 1 }
        if colon < units.count, units[colon] == Char.colon { sink.add(.key, index, end) }
        return end
    }

    private mutating func value(at index: Int) -> Int {
        let unit = units[index]
        if units.matches(Self.important, at: index) {
            let end = index + Self.important.count
            sink.add(.keyword, index, end)
            return end
        }
        if unit == Char.hash {
            return prefixedName(at: index, as: .number)
        }
        let startsNumber =
            Char.isDigit(unit)
            || ((unit == Char.minus || unit == Char.dot) && index + 1 < units.count
                && Char.isDigit(units[index + 1]))
        if startsNumber {
            // The unit belongs to the number: `10px`, `1.5em`, `50%`.
            var end = index + 1
            while end < units.count,
                Char.isWordUnit(units[end]) || units[end] == Char.dot || units[end] == Self.percent
            {
                end += 1
            }
            sink.add(.number, index, end)
            return end
        }
        return isNameUnit(unit) ? endOfName(from: index) : index + 1
    }
}
