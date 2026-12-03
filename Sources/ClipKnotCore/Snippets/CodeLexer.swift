/// The lexer of the programming and configuration languages that differ only in what
/// `CodeSyntax` describes. Every step consumes what it looked at, an unterminated construct
/// included, so no input is searched twice.
struct CodeLexer {
    private static let operatorUnits = Set("=<>!+-*/%|&^~?:".utf16)
    private static let punctuationUnits = Set("()[]{},;.".utf16)

    private let units: [UInt16]
    private let syntax: CodeSyntax
    private let longestKeyword: Int
    private var sink = TokenSink()
    /// How many brackets are open; section headers exist only outside all of them.
    private var depth = 0

    private init(_ units: [UInt16], _ syntax: CodeSyntax) {
        self.units = units
        self.syntax = syntax
        longestKeyword = syntax.longestKeyword
    }

    static func tokens(_ units: [UInt16], _ syntax: CodeSyntax) -> [SnippetToken] {
        var lexer = CodeLexer(units, syntax)
        var index = 0
        while index < units.count {
            // Always move forward, whatever the step returned.
            index = max(lexer.step(at: index), index + 1)
        }
        return lexer.sink.tokens
    }

    private mutating func step(at index: Int) -> Int {
        let unit = units[index]
        if Char.isBlank(unit) || Char.isLineBreak(unit) { return index + 1 }
        if let end = comment(at: index) ?? string(at: index) { return end }
        if let end = prefixed(at: index) { return end }
        if Char.isDigit(unit) {
            let scanned = units.scanDigitLedWord(from: index)
            if scanned.isNumber { sink.add(.number, index, scanned.end) }
            return scanned.end
        }
        if Char.isWordUnit(unit) { return word(at: index) }
        if Self.operatorUnits.contains(unit) { return operators(from: index) }
        if Self.punctuationUnits.contains(unit) { punctuation(at: index) }
        return index + 1
    }

    // MARK: Comments and strings

    private mutating func comment(at index: Int) -> Int? {
        if let block = syntax.blockComment, units.matches(block.open, at: index) {
            let end = endOfBlockComment(from: index, block)
            sink.add(.comment, index, end)
            return end
        }
        if syntax.lineComments.contains(where: { units.matches($0, at: index) }) {
            let end = units.endOfLine(from: index)
            sink.add(.comment, index, end)
            return end
        }
        if syntax.hasBeginEndComments, units.matches(Self.begin, at: index), startsLine(index) {
            let end = endOfBeginEndComment(from: index)
            sink.add(.comment, index, end)
            return end
        }
        return nil
    }

    private static let begin = Array("=begin".utf16)
    private static let end = Array("=end".utf16)

    private func endOfBlockComment(from start: Int, _ block: (open: [UInt16], close: [UInt16]))
        -> Int
    {
        var open = 1
        var position = start + block.open.count
        while position < units.count {
            if units.matches(block.close, at: position) {
                position += block.close.count
                open -= 1
                if open == 0 { return position }
            } else if syntax.nestsBlockComments, units.matches(block.open, at: position) {
                position += block.open.count
                open += 1
            } else {
                position += 1
            }
        }
        return units.count
    }

    private func endOfBeginEndComment(from start: Int) -> Int {
        var position = units.endOfLine(from: start)
        while position < units.count {
            position += 1
            if units.matches(Self.end, at: position) { return units.endOfLine(from: position) }
            position = units.endOfLine(from: position)
        }
        return units.count
    }

    private mutating func string(at index: Int) -> Int? {
        for quote in syntax.quotes where units.matches(quote.open, at: index) {
            let end = endOfString(from: index, quote)
            addString(index, end)
            return end
        }
        if syntax.hasCharacterLiterals, units[index] == Char.singleQuote {
            guard let end = endOfCharacterLiteral(from: index) else { return index + 1 }
            sink.add(.string, index, end)
            return end
        }
        return nil
    }

    /// A string followed by the key separator is a key.
    private mutating func addString(_ start: Int, _ end: Int) {
        sink.add(isKey(endingAt: end) ? .key : .string, start, end)
    }

    private func endOfString(from start: Int, _ quote: CodeSyntax.Quote) -> Int {
        var position = start + quote.open.count
        while position < units.count {
            let unit = units[position]
            if !quote.spansLines, Char.isLineBreak(unit) { return position }
            if unit == quote.escape, position + 1 < units.count {
                // A line break stays where it is, so a one-line string still ends at it.
                position += Char.isLineBreak(units[position + 1]) ? 1 : 2
            } else if units.matches(quote.close, at: position) {
                position += quote.close.count
                guard quote.doubles, units.matches(quote.close, at: position) else {
                    return position
                }
                position += quote.close.count
            } else {
                position += 1
            }
        }
        return units.count
    }

    /// The end of `'x'` or of an escape such as `'\u{1F600}'`; nil for a lone apostrophe, such
    /// as the one of a Rust lifetime.
    private func endOfCharacterLiteral(from start: Int) -> Int? {
        let first = start + 1
        guard first < units.count, !Char.isLineBreak(units[first]) else { return nil }
        if units[first] != Char.backslash {
            let width = UTF16.isLeadSurrogate(units[first]) ? 2 : 1
            let close = first + width
            return close < units.count && units[close] == Char.singleQuote ? close + 1 : nil
        }
        let longestEscape = 12
        var position = first + 2
        while position < min(units.count, first + longestEscape) {
            if units[position] == Char.singleQuote { return position + 1 }
            if Char.isLineBreak(units[position]) { return nil }
            position += 1
        }
        return nil
    }

    // MARK: Constructs led by a mark

    private mutating func prefixed(at index: Int) -> Int? {
        if let end = rawString(at: index) { return end }
        let unit = units[index]
        if syntax.sigils.contains(unit) { return variable(at: index) }
        if syntax.hasHashDirectives, unit == Char.hash { return directive(at: index) }
        if syntax.hasDashParameters, unit == Char.minus, index + 1 < units.count,
            Char.isASCIILetter(units[index + 1]), index == 0 || Char.isBlank(units[index - 1])
        {
            let end = endOfName(from: index + 1)
            sink.add(.variable, index, end)
            return end
        }
        if syntax.hasSectionHeaders, depth == 0, unit == Char.openBracket, startsLine(index) {
            let lineEnd = units.endOfLine(from: index)
            var end = index
            while end < lineEnd, units[end] != Char.closeBracket { end += 1 }
            while end < lineEnd, units[end] == Char.closeBracket { end += 1 }
            sink.add(.keyword, index, end)
            return end
        }
        return nil
    }

    private mutating func rawString(at index: Int) -> Int? {
        for prefix in syntax.rawStringPrefixes where units.matches(prefix, at: index) {
            var quote = index + prefix.count
            while quote < units.count, units[quote] == Char.hash { quote += 1 }
            let marks = quote - index - prefix.count
            // Without a prefix, at least one mark tells a raw string from a plain one.
            guard quote < units.count, units[quote] == Char.doubleQuote,
                !prefix.isEmpty || marks > 0
            else { continue }
            let end = endOfRawString(from: quote + 1, marks: marks)
            sink.add(.string, index, end)
            return end
        }
        return nil
    }

    /// The index after the quote that is followed by `marks` hash marks.
    private func endOfRawString(from start: Int, marks: Int) -> Int {
        var position = start
        while position < units.count {
            guard units[position] == Char.doubleQuote else {
                position += 1
                continue
            }
            var end = position + 1
            while end < units.count, end - position - 1 < marks, units[end] == Char.hash {
                end += 1
            }
            if end - position - 1 == marks { return end }
            position = end
        }
        return units.count
    }

    private mutating func variable(at start: Int) -> Int {
        var name = start + 1
        if name < units.count, units[name] == units[start] { name += 1 }
        let end = endOfName(from: name)
        guard end > name else { return name }
        sink.add(.variable, start, end)
        return end
    }

    /// `#include` and the like. A run of `#` without a name is passed over as a whole.
    private mutating func directive(at start: Int) -> Int {
        var name = start
        while name < units.count, units[name] == Char.hash { name += 1 }
        guard name == start + 1 else { return name }
        let end = endOfName(from: name)
        if end > name { sink.add(.keyword, start, end) }
        return end
    }

    // MARK: Words, operators and punctuation

    private func isNameUnit(_ unit: UInt16) -> Bool {
        Char.isWordUnit(unit) || (syntax.hasDashedNames && unit == Char.minus)
    }

    private func endOfName(from start: Int) -> Int {
        var end = start
        while end < units.count, isNameUnit(units[end]) { end += 1 }
        return end
    }

    private mutating func word(at start: Int) -> Int {
        let end = endOfName(from: start)
        // A raw string prefix is a word of its own, so it is looked for before this.
        if end - start <= longestKeyword, isKeyword(start, end) {
            sink.add(.keyword, start, end)
        } else if isKey(endingAt: end) {
            sink.add(.key, start, end)
        }
        return end
    }

    private func isKeyword(_ start: Int, _ end: Int) -> Bool {
        let word = String(decoding: units[start..<end], as: UTF16.self)
        return syntax.keywords.contains(syntax.ignoresCase ? word.lowercased() : word)
    }

    private func isKey(endingAt end: Int) -> Bool {
        guard let keys = syntax.keys else { return false }
        var position = end
        while position < units.count, Char.isBlank(units[position]) { position += 1 }
        guard position < units.count else { return false }
        switch keys {
        case .beforeColon: return units[position] == Char.colon
        case .beforeEquals:
            // `==` compares and `=>` pairs; neither assigns.
            guard units[position] == Char.equals else { return false }
            let next = position + 1
            return next >= units.count
                || (units[next] != Char.equals && units[next] != Char.greaterThan)
        }
    }

    private mutating func operators(from start: Int) -> Int {
        var end = start + 1
        while end < units.count, Self.operatorUnits.contains(units[end]), !startsComment(end) {
            end += 1
        }
        sink.add(.op, start, end)
        return end
    }

    private func startsComment(_ index: Int) -> Bool {
        if let block = syntax.blockComment, units.matches(block.open, at: index) { return true }
        return syntax.lineComments.contains { units.matches($0, at: index) }
    }

    private mutating func punctuation(at index: Int) {
        let unit = units[index]
        if unit == Char.openBracket || unit == Char.openBrace { depth += 1 }
        if unit == Char.closeBracket || unit == Char.closeBrace { depth = max(depth - 1, 0) }
        sink.add(.punctuation, index, index + 1)
    }

    private func startsLine(_ index: Int) -> Bool {
        var position = index - 1
        while position >= 0, Char.isBlank(units[position]) { position -= 1 }
        return position < 0 || Char.isLineBreak(units[position])
    }
}
