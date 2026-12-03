/// The lexers of the languages that are read line by line: INI, Markdown and Dockerfile.

extension Array where Element == UInt16 {
    /// Calls `body` with the range of every line, its line break excluded.
    fileprivate func forEachLine(_ body: (_ start: Int, _ end: Int) -> Void) {
        var start = 0
        while start < count {
            let end = endOfLine(from: start)
            body(start, end)
            start = end + 1
        }
    }

    /// The first index at or after `start` that is not a blank, at most `end`.
    fileprivate func skippingBlanks(from start: Int, to end: Int) -> Int {
        var position = start
        while position < end, Char.isBlank(self[position]) { position += 1 }
        return position
    }
}

// MARK: - INI

struct INILexer {
    private static let words: Set<String> = ["true", "false", "yes", "no", "on", "off"]

    private let units: [UInt16]
    private var sink = TokenSink()

    init(_ units: [UInt16]) { self.units = units }

    mutating func run() -> [SnippetToken] {
        units.forEachLine { scanLine(from: $0, to: $1) }
        return sink.tokens
    }

    private func startsComment(_ unit: UInt16) -> Bool {
        unit == Char.semicolon || unit == Char.hash
    }

    private mutating func scanLine(from lineStart: Int, to end: Int) {
        let start = units.skippingBlanks(from: lineStart, to: end)
        guard start < end else { return }
        if startsComment(units[start]) {
            sink.add(.comment, start, end)
            return
        }
        if units[start] == Char.openBracket {
            var close = start
            while close < end, units[close] != Char.closeBracket { close += 1 }
            sink.add(.keyword, start, min(close + 1, end))
            return
        }
        var separator = start
        while separator < end, units[separator] != Char.equals, units[separator] != Char.colon {
            separator += 1
        }
        guard separator < end else { return }
        var keyEnd = separator
        while keyEnd > start, Char.isBlank(units[keyEnd - 1]) { keyEnd -= 1 }
        sink.add(.key, start, keyEnd)
        sink.add(.op, separator, separator + 1)
        scanValue(from: units.skippingBlanks(from: separator + 1, to: end), to: end)
    }

    /// A value is free text; only one that is a whole string, number or switch is coloured.
    private mutating func scanValue(from start: Int, to end: Int) {
        guard start < end else { return }
        var commentStart = start + 1
        while commentStart < end,
            !(startsComment(units[commentStart]) && Char.isBlank(units[commentStart - 1]))
        {
            commentStart += 1
        }
        var valueEnd = min(commentStart, end)
        while valueEnd > start, Char.isBlank(units[valueEnd - 1]) { valueEnd -= 1 }
        classify(start, valueEnd)
        if commentStart < end { sink.add(.comment, commentStart, end) }
    }

    private mutating func classify(_ start: Int, _ end: Int) {
        let first = units[start]
        if first == Char.doubleQuote || first == Char.singleQuote {
            if end - start > 1, units[end - 1] == first { sink.add(.string, start, end) }
        } else if Char.isDigit(first) {
            let scanned = units.scanDigitLedWord(from: start)
            if scanned.isNumber, scanned.end == end { sink.add(.number, start, end) }
        } else if end - start <= 5,
            Self.words.contains(String(decoding: units[start..<end], as: UTF16.self).lowercased())
        {
            sink.add(.keyword, start, end)
        }
    }
}

// MARK: - Markdown

struct MarkdownLexer {
    private static let fences = ["```", "~~~"].map { Array($0.utf16) }

    private let units: [UInt16]
    private var sink = TokenSink()
    /// The mark of the code block the current line is in.
    private var fence: [UInt16]?

    init(_ units: [UInt16]) { self.units = units }

    mutating func run() -> [SnippetToken] {
        units.forEachLine { scanLine(from: $0, to: $1) }
        return sink.tokens
    }

    private mutating func scanLine(from lineStart: Int, to end: Int) {
        let start = units.skippingBlanks(from: lineStart, to: end)
        guard start < end else { return }
        if let open = fence {
            sink.add(.string, start, end)
            if units.matches(open, at: start) { fence = nil }
            return
        }
        if let opened = Self.fences.first(where: { units.matches($0, at: start) }) {
            fence = opened
            sink.add(.string, start, end)
        } else if isHeading(from: start, to: end) {
            sink.add(.keyword, start, end)
        } else if units[start] == Char.greaterThan {
            sink.add(.comment, start, end)
        } else {
            scanInline(from: scanListMarker(from: start, to: end), to: end)
        }
    }

    private func isHeading(from start: Int, to end: Int) -> Bool {
        var position = start
        while position < end, position - start < 7, units[position] == Char.hash { position += 1 }
        let level = position - start
        return (1...6).contains(level) && (position == end || Char.isBlank(units[position]))
    }

    private mutating func scanListMarker(from start: Int, to end: Int) -> Int {
        var position = start
        while position < end, Char.isDigit(units[position]) { position += 1 }
        let isNumbered = position > start && position < end && units[position] == Char.dot
        let isBulleted =
            position == start
            && (units[start] == Char.minus || units[start] == Char.star
                || units[start] == Char.plus)
        guard isNumbered || isBulleted, position + 1 < end, Char.isBlank(units[position + 1])
        else { return start }
        sink.add(.punctuation, start, position + 1)
        return position + 1
    }

    /// Inline code and links. A search that found nothing is not repeated on the same line.
    private mutating func scanInline(from start: Int, to end: Int) {
        var index = start
        var linkText: Int?
        var hasBacktickAhead = true
        var hasParenthesisAhead = true
        while index < end {
            let unit = units[index]
            if unit == Char.backtick, hasBacktickAhead {
                var open = index
                while open < end, units[open] == Char.backtick { open += 1 }
                var close = open
                while close < end, units[close] != Char.backtick { close += 1 }
                hasBacktickAhead = close < end
                while close < end, units[close] == Char.backtick { close += 1 }
                if hasBacktickAhead {
                    sink.add(.string, index, close)
                    linkText = nil
                    index = close
                } else {
                    index = open
                }
            } else if unit == Char.openBracket {
                linkText = index + 1
                index += 1
            } else if unit == Char.closeBracket, hasParenthesisAhead, index + 1 < end,
                units[index + 1] == Char.openParen
            {
                var close = index + 2
                while close < end, units[close] != Char.closeParen { close += 1 }
                hasParenthesisAhead = close < end
                if hasParenthesisAhead {
                    if let text = linkText {
                        sink.add(.key, text, index)
                        sink.add(.variable, index + 2, close)
                        linkText = nil
                    }
                    // Past what was searched, with a link or without.
                    index = close + 1
                } else {
                    index += 2
                }
            } else {
                index += 1
            }
        }
    }
}

// MARK: - Dockerfile

struct DockerfileLexer {
    private static let instructions: Set<String> = [
        "ADD", "ARG", "CMD", "COPY", "ENTRYPOINT", "ENV", "EXPOSE", "FROM", "HEALTHCHECK",
        "LABEL", "MAINTAINER", "ONBUILD", "RUN", "SHELL", "STOPSIGNAL", "USER", "VOLUME",
        "WORKDIR",
    ]
    private static let longestInstruction = 11

    private let units: [UInt16]
    private var sink = TokenSink()
    /// The line goes on from the one before, so it does not start with an instruction.
    private var isContinuation = false
    private var isFrom = false

    init(_ units: [UInt16]) { self.units = units }

    mutating func run() -> [SnippetToken] {
        units.forEachLine { scanLine(from: $0, to: $1) }
        return sink.tokens
    }

    private mutating func scanLine(from lineStart: Int, to end: Int) {
        var start = units.skippingBlanks(from: lineStart, to: end)
        guard start < end else { return }
        if units[start] == Char.hash {
            sink.add(.comment, start, end)
            return
        }
        if !isContinuation { start = scanInstruction(from: start, to: end) }
        scanArguments(from: start, to: end)
        isContinuation = units[end - 1] == Char.backslash
    }

    private func endOfWord(from start: Int, to end: Int) -> Int {
        var position = start
        while position < end, Char.isWordUnit(units[position]) { position += 1 }
        return position
    }

    private func uppercasedWord(_ start: Int, _ end: Int) -> String? {
        guard end - start <= Self.longestInstruction else { return nil }
        return String(decoding: units[start..<end], as: UTF16.self).uppercased()
    }

    private mutating func scanInstruction(from start: Int, to end: Int) -> Int {
        let wordEnd = endOfWord(from: start, to: end)
        let word = uppercasedWord(start, wordEnd)
        isFrom = word == "FROM"
        guard let word, Self.instructions.contains(word) else { return start }
        sink.add(.keyword, start, wordEnd)
        return wordEnd
    }

    private mutating func scanArguments(from start: Int, to end: Int) {
        var index = start
        while index < end {
            let unit = units[index]
            let startsWord = index == 0 || Char.isBlank(units[index - 1])
            if unit == Char.doubleQuote || unit == Char.singleQuote {
                let close = units.endOfQuote(
                    from: index, limit: end, escapes: unit == Char.doubleQuote)
                sink.add(.string, index, close)
                index = close
            } else if unit == Char.dollar {
                index = scanVariable(from: index, to: end)
            } else if unit == Char.minus, startsWord, index + 1 < end,
                units[index + 1] == Char.minus
            {
                var flagEnd = index + 2
                while flagEnd < end,
                    Char.isWordUnit(units[flagEnd]) || units[flagEnd] == Char.minus
                {
                    flagEnd += 1
                }
                sink.add(.variable, index, flagEnd)
                index = flagEnd
            } else if unit == Char.pipe || unit == Char.ampersand || unit == Char.semicolon {
                var operatorEnd = index + 1
                while operatorEnd < end, units[operatorEnd] == unit { operatorEnd += 1 }
                sink.add(.op, index, operatorEnd)
                index = operatorEnd
            } else if Char.isWordUnit(unit) {
                let wordEnd = endOfWord(from: index, to: end)
                if isFrom, startsWord, uppercasedWord(index, wordEnd) == "AS" {
                    sink.add(.keyword, index, wordEnd)
                }
                index = wordEnd
            } else {
                index += 1
            }
        }
    }

    private mutating func scanVariable(from start: Int, to end: Int) -> Int {
        var position = start + 1
        if position < end, units[position] == Char.openBrace {
            while position < end, units[position] != Char.closeBrace { position += 1 }
            position = min(position + 1, end)
        } else {
            position = endOfWord(from: position, to: end)
        }
        if position > start + 1 { sink.add(.variable, start, position) }
        return position
    }
}
