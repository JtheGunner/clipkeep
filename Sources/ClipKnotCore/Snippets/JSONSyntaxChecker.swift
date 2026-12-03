/// The JSON part of `SnippetValidator`: unterminated strings, bad escapes and numbers, unbalanced
/// brackets and misplaced separators in one JSON document. What is common in snippets without
/// being plain JSON (comments, a bare `"key": value` fragment, JSON lines, anonymiser
/// placeholders, templates, `...`, `NaN`) is `notChecked`.
struct JSONSyntaxChecker {
    /// What may come next.
    private enum Expecting {
        case value
        /// Right after `[`.
        case valueOrEnd
        case key
        /// Right after `{`.
        case keyOrEnd
        case colon
        case commaOrEnd
        /// The document is complete.
        case nothing
    }

    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
    private static let literals = ["true", "false", "null"].map { Array($0.utf8) }
    private static let foreignLiterals = ["NaN", "Infinity", "undefined"].map { Array($0.utf8) }
    private static let simpleEscapes = Set("\"\\/bfnrt".utf8)

    private let bytes: [UInt8]
    private var index = 0
    private var expecting = Expecting.value
    /// The open brackets, innermost last.
    private var open: [UInt8] = []
    private var sawLineBreakAfterDocument = false
    /// Whether the document is a bare string, which a following `:` turns into a fragment.
    private var isBareString = false

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func run() throws(SyntaxProblem) -> SnippetCheck {
        if bytes.starts(with: Self.byteOrderMark) { index = Self.byteOrderMark.count }
        while index < bytes.count {
            let byte = bytes[index]
            if ASCII.isWhitespace(byte) {
                sawLineBreakAfterDocument =
                    sawLineBreakAfterDocument || (expecting == .nothing && byte == ASCII.lineFeed)
                index += 1
                continue
            }
            let start = index
            try step(byte)
            guard index > start else { throw .notChecked }
        }
        if let innermost = open.last {
            throw .invalid("Klammer \(Character(UnicodeScalar(innermost))) nicht geschlossen")
        }
        guard expecting == .nothing else { throw .invalid("Wert fehlt") }
        return .valid
    }

    private mutating func step(_ byte: UInt8) throws(SyntaxProblem) {
        // Comments, placeholders, templates and elisions.
        if byte == ASCII.slash || byte == ASCII.less || byte == ASCII.dollar
            || byte == ASCII.period || startsTemplate()
        {
            throw .notChecked
        }
        switch expecting {
        case .value, .valueOrEnd:
            if byte == ASCII.closeBracket, expecting == .valueOrEnd { return try close(byte) }
            try value(byte)
        case .key, .keyOrEnd:
            if byte == ASCII.closeBrace, expecting == .keyOrEnd { return try close(byte) }
            if byte == ASCII.closeBrace { throw .invalid("Komma vor } ist zu viel") }
            guard byte == ASCII.doubleQuote else {
                throw .invalid("Schlüssel braucht Anführungszeichen \"")
            }
            try string()
            expecting = .colon
        case .colon:
            guard byte == ASCII.colon else { throw .invalid("Doppelpunkt nach Schlüssel fehlt") }
            index += 1
            expecting = .value
        case .commaOrEnd:
            if byte == ASCII.closeBrace || byte == ASCII.closeBracket { return try close(byte) }
            guard byte == ASCII.comma else { throw .invalid("Komma fehlt") }
            index += 1
            expecting = open.last == ASCII.openBrace ? .key : .value
        case .nothing:
            // A second document on its own line is JSON lines; a colon or comma after a bare
            // value is a fragment of a larger document.
            let isNextDocument =
                sawLineBreakAfterDocument
                && (byte == ASCII.openBrace || byte == ASCII.openBracket)
            if isNextDocument || byte == ASCII.comma || (isBareString && byte == ASCII.colon) {
                throw .notChecked
            }
            throw .invalid("Text nach dem Ende des Dokuments")
        }
    }

    private func startsTemplate() -> Bool {
        bytes[index] == ASCII.openBrace
            && (bytes.byte(at: index + 1) == ASCII.openBrace
                || bytes.byte(at: index + 1) == ASCII.percent)
    }

    private mutating func value(_ byte: UInt8) throws(SyntaxProblem) {
        switch byte {
        case ASCII.openBrace, ASCII.openBracket:
            open.append(byte)
            index += 1
            expecting = byte == ASCII.openBrace ? .keyOrEnd : .valueOrEnd
            return
        case ASCII.doubleQuote:
            isBareString = open.isEmpty
            try string()
        case ASCII.singleQuote:
            throw .invalid("Anführungszeichen ' gibt es in JSON nicht")
        case ASCII.closeBracket:
            throw .invalid("Komma vor ] ist zu viel oder ein Wert fehlt")
        case ASCII.dash:
            try number()
        case _ where ASCII.isDigit(byte):
            try number()
        case _ where ASCII.isLetter(byte):
            try literal()
        default:
            throw .invalid("Wert fehlt")
        }
        finishValue()
    }

    private mutating func finishValue() {
        expecting = open.isEmpty ? .nothing : .commaOrEnd
    }

    private mutating func close(_ byte: UInt8) throws(SyntaxProblem) {
        let opening = byte == ASCII.closeBrace ? ASCII.openBrace : ASCII.openBracket
        guard open.popLast() == opening else {
            throw .invalid("Klammer \(Character(UnicodeScalar(byte))) passt nicht")
        }
        index += 1
        finishValue()
    }

    private mutating func string() throws(SyntaxProblem) {
        index += 1
        while index < bytes.count {
            let byte = bytes[index]
            if byte == ASCII.doubleQuote {
                index += 1
                return
            }
            if byte == ASCII.lineFeed || byte == ASCII.carriageReturn { break }
            if byte < ASCII.space { throw .invalid("Steuerzeichen in einer Zeichenkette") }
            if byte == ASCII.backslash {
                try escape()
            } else {
                index += 1
            }
        }
        throw .invalid("Anführungszeichen \" nicht geschlossen")
    }

    private mutating func escape() throws(SyntaxProblem) {
        guard let next = bytes.byte(at: index + 1) else {
            throw .invalid("Anführungszeichen \" nicht geschlossen")
        }
        if Self.simpleEscapes.contains(next) {
            index += 2
            return
        }
        let digits = bytes.dropFirst(index + 2).prefix(4)
        guard next == UInt8(ascii: "u"), digits.count == 4,
            digits.allSatisfy({ Character(UnicodeScalar($0)).isHexDigit })
        else { throw .invalid("Ungültige Escape-Folge in einer Zeichenkette") }
        index += 6
    }

    private mutating func number() throws(SyntaxProblem) {
        if bytes[index] == ASCII.dash { index += 1 }
        // `-Infinity`
        if let byte = bytes.byte(at: index), ASCII.isLetter(byte) { return try literal() }
        if bytes.byte(at: index) == UInt8(ascii: "0"), let next = bytes.byte(at: index + 1),
            ASCII.isDigit(next)
        {
            throw .invalid("Zahl mit führender Null")
        }
        try digits()
        if bytes.byte(at: index) == ASCII.period {
            index += 1
            try digits()
        }
        if let byte = bytes.byte(at: index), byte == UInt8(ascii: "e") || byte == UInt8(ascii: "E")
        {
            index += 1
            if let sign = bytes.byte(at: index), sign == ASCII.plus || sign == ASCII.dash {
                index += 1
            }
            try digits()
        }
        if let byte = bytes.byte(at: index), ASCII.isIdentifier(byte) {
            throw .invalid("Ungültige Zahl")
        }
    }

    private mutating func digits() throws(SyntaxProblem) {
        let start = index
        while index < bytes.count, ASCII.isDigit(bytes[index]) { index += 1 }
        guard index > start else { throw .invalid("Ungültige Zahl") }
    }

    private mutating func literal() throws(SyntaxProblem) {
        let start = index
        while index < bytes.count, ASCII.isIdentifier(bytes[index]) { index += 1 }
        let word = Array(bytes[start..<index])
        if Self.literals.contains(word) { return }
        if Self.foreignLiterals.contains(word) { throw .notChecked }
        // `{a: 1}` is caught as a key; any other bare word is not a JSON value.
        throw .invalid("Text ohne Anführungszeichen")
    }
}
