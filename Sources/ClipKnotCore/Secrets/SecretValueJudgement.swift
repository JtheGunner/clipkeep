import Foundation

/// Decides whether a captured value is a secret or only stands for one.
///
/// The values are slices of the scanned text. Some decisions also read what surrounds them: a
/// bracket placeholder with spaces in it, the user of a URL and the quote in front of a value.
extension SecretDetector {
    private static let wordPlaceholder = try! NSRegularExpression(
        pattern: #"^(?i:password|changeme|example|null|none|your_[a-z0-9_\-]*)"#)
    /// `$NAME` in a single letter case (a mixed one reads like a password) or `$1`.
    private static let variablePlaceholder = try! NSRegularExpression(
        pattern: #"^\$(?:[A-Z_][A-Z0-9_]*|[a-z_][a-z0-9_]*|[0-9]{1,2})"#)
    /// `{name}`, `%s`, `%(name)s`, `#{…}` and `\(…)`.
    private static let templateMarker = try! NSRegularExpression(
        pattern: #"^(?:\{[A-Za-z0-9_.]{0,64}+\}|%(?:\([A-Za-z0-9_.]{1,64}+\))?[sd]"#
            + #"|#\{[^{}]{0,128}+\}|\\\([^()]{0,128}+(?:\([^()]{0,128}+\)[^()]{0,64}+)?\))"#)
    /// A path below a variable: `${HOME}/.aws/credentials`, `$(pwd)/token`.
    private static let variablePath = try! NSRegularExpression(
        pattern: #"^\$(?:\{[^{}]{0,128}+\}|\([^()]{0,128}+\)"#
            + #"|[A-Z_][A-Z0-9_]*+|[a-z_][a-z0-9_]*+)/"#)
    /// A member or element of something: `a.b?.c`, `a[i]`, `a!.b`.
    private static let memberAccess = try! NSRegularExpression(
        pattern: #"^[A-Za-z_$@][A-Za-z0-9_$]{0,128}+"#
            + #"(?:[?!]?+\.?+\[[^\[\]()]{0,64}+\]"#
            + #"|(?:[?!]?+\.|::|->)[A-Za-z_$][A-Za-z0-9_$]{0,128}+){1,16}+"#
            + #"[?!]{0,4}+[)\]}.:]{0,8}+$"#)
    /// A quoted value that is the code between two strings, quotes of the other kind included:
    /// `'" + name + "'`.
    private static let nestedConcatenation = try! NSRegularExpression(
        pattern: #"^["']\s*+(?:\+|\.|\|\||&|,)[\s\S]*(?:\+|\.|\|\||&|,)\s*+["']$"#)
    /// How far back on its line the quotes in front of a value are counted.
    private static let quoteReach = 1024
    /// A port number followed by a query or fragment, and one followed by `?name=`.
    private static let port = try! NSRegularExpression(pattern: #"^\d{1,5}[?#]"#)
    private static let portAndParameter = try! NSRegularExpression(
        pattern: #"^\d{1,5}\?[A-Za-z0-9_.\-\[\]]{1,64}="#)
    private static let mask = try! NSRegularExpression(
        pattern: #"^(?:\*+|[xX]{3,}|\.{3,}|…+|•+)$"#)
    /// A name, also chained: `a.b?.c`, `A::b`, `$a->b`, `a[0].b`.
    private static let nameChain =
        #"^[A-Za-z_$@][A-Za-z0-9_$]{0,128}+"#
        + #"(?:(?:\[[^\[\]()]{0,64}+\])?+(?:\.|\?\.|!\.|::|->)[A-Za-z_$][A-Za-z0-9_$]{0,128}+)"#
        + #"{0,16}+"#
    /// `name(`, also generic (`Name<T>(`).
    private static let callStart = try! NSRegularExpression(
        pattern: nameChain + #"(?:<[A-Za-z0-9_.,?\[\]]{0,64}+>)?+[?!]?+\("#)
    /// `name)`: the last argument of a call around the key, as in `login(password: value)`.
    private static let lastArgument = try! NSRegularExpression(
        pattern: nameChain + #"[\]}?!]{0,4}+\)(?:$|[)\]}{.?!:`])"#)
    /// What may follow a placeholder without being part of a value.
    private static let trailingPunctuation: Set<Character> = [
        ".", ",", ";", ":", "!", "?", ")", "]", "}", ">", "\"", "'", "`", "\\",
    ]
    /// A rest behind a bracket placeholder that starts like this is the code around it.
    private static let restStarts: Set<Character> = ["&", "|", "<", ">", ")", "]", "}"]
    private static let brackets: [(open: String, close: Character, nesting: Character?)] = [
        ("${", "}", "{"), ("$(", ")", "("), ("{{", "}", "{"), ("<", ">", nil),
    ]
    /// How far a placeholder with spaces in it is followed on its line.
    private static let openPlaceholderReach = 256

    /// A key/value hint only counts when the value is not a placeholder, a call or an identifier.
    static func looksLikeSecretValue(_ value: Substring) -> Bool {
        if isPlaceholder(value) || looksLikeCode(value) { return false }
        if isMemberAccess(value) || isVariablePath(value) { return false }
        let text = String(value)
        let isIdentifier =
            identifierLike.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        if isIdentifier, !value.contains(where: \.isNumber) { return false }
        // The length first: it reads twelve characters, the other tests the whole value.
        return !value.dropFirst(11).isEmpty || value.contains(where: \.isNumber)
            || value.contains(where: \.isUppercase)
    }

    /// Whether the whole value stands for a secret instead of being one.
    static func isPlaceholder(_ value: Substring) -> Bool {
        // Only these characters start a word or variable placeholder.
        if let first = value.first, "$pPcCeEnNyY".contains(first) {
            let text = String(value)
            let pattern = first == "$" ? variablePlaceholder : wordPlaceholder
            if let rest = rest(of: text, behind: pattern),
                rest.allSatisfy(trailingPunctuation.contains) || isURLHost(rest, behind: value)
            {
                return true
            }
        }
        if let first = value.first, "{%#\\".contains(first),
            let rest = rest(of: String(value), behind: templateMarker),
            endsPlaceholder(rest, of: value)
        {
            return true
        }
        guard let bracket = brackets.first(where: { value.hasPrefix($0.open) }) else {
            return false
        }
        var depth = 0
        var index = value.index(value.startIndex, offsetBy: bracket.open.count)
        while index < value.endIndex {
            let character = value[index]
            if character == bracket.nesting {
                depth += 1
            } else if character == bracket.close {
                if depth == 0 { break }
                depth -= 1
            }
            index = value.index(after: index)
        }
        guard index < value.endIndex else { return isOpenPlaceholder(value, bracket: bracket) }
        var rest = value[value.index(after: index)...]
        // `{{name}}` closes twice.
        if bracket.open == "{{" {
            guard rest.first == "}" else { return false }
            rest = rest.dropFirst()
        }
        return endsPlaceholder(rest, of: value)
    }

    /// Whether `rest`, behind a bracket or template placeholder, is not part of a value.
    private static func endsPlaceholder(_ rest: Substring, of value: Substring) -> Bool {
        if isURLHost(rest, behind: value) { return true }
        let remainder = rest.drop {
            trailingPunctuation.contains($0) && !restStarts.contains($0)
        }
        return remainder.first.map(restStarts.contains) ?? true
    }

    /// A mask such as `***`, which hides a value instead of being one.
    static func isMask(_ value: Substring) -> Bool {
        let text = String(value)
        return mask.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Whether a name chain reads like code. Dots alone do not make it one: only an element
    /// (`a[i]`), an optional or forced step (`a?.b`, `a!.b`) or a forced result (`a.b!`).
    private static func isMemberAccess(_ value: Substring) -> Bool {
        guard value.utf8.contains(where: { "[!?".utf8.contains($0) }) else { return false }
        let text = String(value)
        let range = NSRange(text.startIndex..., in: text)
        guard memberAccess.firstMatch(in: text, range: range) != nil else { return false }
        if ["[", "?.", "!."].contains(where: text.contains) { return true }
        return text.contains(".") && text.reversed().drop { ")}]:".contains($0) }.first == "!"
    }

    private static func isVariablePath(_ value: Substring) -> Bool {
        value.first == "$" && rest(of: String(value), behind: variablePath) != nil
    }

    /// Whether a quoted value is code between two strings, as in `"mysql -p" + pw + " db"`: the
    /// quote in front of it closes a string and an operator or a space follows.
    static func isConcatenation(_ value: Substring) -> Bool {
        guard let first = value.first else { return false }
        if first == "\"" || first == "'" {
            let text = String(value)
            let range = NSRange(text.startIndex..., in: text)
            return nestedConcatenation.firstMatch(in: text, range: range) != nil
        }
        guard first.isWhitespace || "+.,&|".contains(first) else { return false }
        // Bytes, as a text full of such values reads this far for each of them.
        var before = value.base.utf8[..<value.startIndex].suffix(quoteReach)
        // Without the start of the line within reach, the parity of its quotes says nothing.
        var isLineStartSeen = before.startIndex == value.base.startIndex
        guard let quote = before.popLast(),
            quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'")
        else { return false }
        var isOpen = false
        var isEscaped = false
        for byte in before {
            if byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") {
                isOpen = false
                isLineStartSeen = true
            } else if byte == quote, !isEscaped {
                isOpen.toggle()
            }
            isEscaped = byte == UInt8(ascii: "\\") && !isEscaped
        }
        return isOpen && isLineStartSeen
    }

    /// An expression in parentheses, or a call that stays open, ends the value or is chained on.
    static func looksLikeCode(_ value: Substring) -> Bool {
        // `\(name)` interpolates in Swift.
        if value.hasPrefix("(") || value.hasPrefix(#"\("#) { return true }
        // Without a parenthesis there is no code to look for.
        guard value.utf8.contains(where: { $0 == UInt8(ascii: "(") || $0 == UInt8(ascii: ")") })
        else { return false }
        let text = String(value)
        let range = NSRange(text.startIndex..., in: text)
        if lastArgument.firstMatch(in: text, range: range) != nil { return true }
        guard let match = callStart.firstMatch(in: text, range: range),
            let call = Range(match.range, in: text)
        else { return false }
        var depth = 1
        var index = call.upperBound
        while index < text.endIndex {
            if text[index] == "(" { depth += 1 }
            if text[index] == ")" { depth -= 1 }
            if depth == 0 { break }
            index = text.index(after: index)
        }
        guard index < text.endIndex else { return true }
        let next = text.index(after: index)
        if next == text.endIndex || ".?!".contains(text[next]) { return true }
        return text.reversed().drop { "{}]:.`".contains($0) }.first == ")"
    }

    /// At least one word of a quoted phrase mixes letters with digits or symbols, so prose such
    /// as a label or a hint does not count.
    static func looksLikeSecretPhrase(_ value: Substring) -> Bool {
        guard value.contains(where: \.isWhitespace), !isPlaceholder(value), !isVariablePath(value)
        else { return false }
        return value.split(whereSeparator: \.isWhitespace).contains { word in
            let trimmed = word.reversed().drop { trailingPunctuation.contains($0) }
            return trimmed.contains(where: \.isLetter)
                && trimmed.contains { $0.isNumber || "!@#$%^&*+=~".contains($0) }
        }
    }

    private static func rest(of text: String, behind pattern: NSRegularExpression) -> Substring? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = pattern.firstMatch(in: text, range: range),
            let found = Range(match.range, in: text)
        else { return nil }
        return text[found.upperBound...]
    }

    /// `${VAR:-a b}`, `<your key>` and `$(cat file)` end at a space, before their closing bracket.
    private static func isOpenPlaceholder(
        _ value: Substring, bracket: (open: String, close: Character, nesting: Character?)
    ) -> Bool {
        let following = value.base[value.endIndex...].prefix(openPlaceholderReach)
        if bracket.open == "<", following.first != " ", following.first != "\t" { return false }
        return following.prefix { !$0.isNewline }.contains(bracket.close)
    }

    /// Whether `value` is the password of a URL and `rest` its `@host`, as in
    /// `https://x-access-token:${TOKEN}@github.com`, which the key/value rule reads as one value.
    private static func isURLHost(_ rest: Substring, behind value: Substring) -> Bool {
        rest.first == "@" && urlUser(before: value) != nil
    }

    /// Whether a URL "password" is a port with a query or fragment behind a host:
    /// `https://example.com:443#team@b`, `https://host:8080?mail=a@b`. Without a host in front
    /// of the colon it cannot be one.
    static func isPortAndQuery(_ value: Substring) -> Bool {
        let text = String(value)
        guard rest(of: text, behind: port) != nil, let host = urlUser(before: value),
            !host.isEmpty
        else { return false }
        if rest(of: text, behind: portAndParameter) != nil { return true }
        return !host.contains("@") && (host.contains(".") || host.lowercased() == "localhost")
    }

    /// What stands between `://` and the `:` in front of `value`; nil outside a URL.
    private static func urlUser(before value: Substring) -> String? {
        var before = value.base[..<value.startIndex].unicodeScalars.suffix(256)[...]
        guard before.popLast() == ":" else { return nil }
        var user: [Unicode.Scalar] = []
        while let last = before.last, !"/ \t\n\"'".unicodeScalars.contains(last) {
            user.append(before.removeLast())
        }
        guard String(String.UnicodeScalarView(before.suffix(3))) == "://" else { return nil }
        return String(String.UnicodeScalarView(user.reversed()))
    }
}
