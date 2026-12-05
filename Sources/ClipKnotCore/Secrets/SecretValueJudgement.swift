import Foundation

/// Decides whether a captured value is a secret or only stands for one.
///
/// The values are slices of the scanned text. Some decisions also read what surrounds them: a
/// bracket placeholder with spaces in it, and a placeholder as the password of a URL.
extension SecretDetector {
    private static let wordPlaceholder = try! NSRegularExpression(
        pattern: #"^(?i:password|changeme|example|null|none|your_[a-z0-9_\-]*)"#)
    /// `$NAME` in a single letter case; a mixed one reads like a password.
    private static let variablePlaceholder = try! NSRegularExpression(
        pattern: #"^\$(?:[A-Z_][A-Z0-9_]*|[a-z_][a-z0-9_]*)"#)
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
        guard value.contains(where: \.isWhitespace), !isPlaceholder(value) else { return false }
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
        guard rest.first == "@" else { return false }
        var before = value.base[..<value.startIndex].unicodeScalars.suffix(256)[...]
        guard before.popLast() == ":" else { return false }
        while let last = before.last, !"/@ \t\n\"'".unicodeScalars.contains(last) {
            before.removeLast()
        }
        return String(String.UnicodeScalarView(before.suffix(3))) == "://"
    }
}
