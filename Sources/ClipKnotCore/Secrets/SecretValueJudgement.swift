import Foundation

/// Decides whether a captured value is a secret or only stands for one.
///
/// The values are slices of the scanned text. Some decisions also read what surrounds them: a
/// bracket placeholder with spaces in it, the user of a URL and the quote in front of a value.
extension SecretDetector {
    private static let wordPlaceholder = try! NSRegularExpression(
        pattern: #"^(?i:password|changeme|example|null|none|your_[a-z0-9_\-]*)"#)
    /// `$NAME` in a single letter case (a mixed one reads like a password) or `$1`. Docker
    /// Compose and Makefiles write `$$NAME` for a variable the shell reads later.
    private static let variablePlaceholder = try! NSRegularExpression(
        pattern: #"^\$(?:\$?+(?:[A-Z_][A-Z0-9_]*|[a-z_][a-z0-9_]*)|[0-9]{1,2})"#)
    /// `{name}`, `%s`, `%(name)s`, `#{…}` and `\(…)`.
    private static let templateMarker = try! NSRegularExpression(
        pattern: #"^(?:\{[A-Za-z0-9_.]{0,64}+\}|%(?:\([A-Za-z0-9_.]{1,64}+\))?[sd]"#
            + #"|#\{[^{}]{0,128}+\}|\\\([^()]{0,128}+(?:\([^()]{0,128}+\)[^()]{0,64}+)?\))"#)
    /// A path below a variable: `${HOME}/.aws/credentials`, `$(pwd)/token`.
    private static let variablePath = try! NSRegularExpression(
        pattern: #"^\$\$?+(?:\{[^{}]{0,128}+\}|\([^()]{0,128}+\)"#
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
    /// A port number followed by what can start a query or end a URL in code, and one followed
    /// by a `name=` parameter.
    private static let port = try! NSRegularExpression(pattern: #"^\d{1,5}[?#&;|]"#)
    private static let portAndParameter = try! NSRegularExpression(
        pattern: #"^\d{1,5}[?&;][A-Za-z0-9_.\-\[\]]{1,64}="#)
    private static let mask = try! NSRegularExpression(
        pattern: #"^(?:\*+|[xX]{3,}|\.{3,}|…+|•+)$"#)
    /// A name that only begins like a placeholder: `passwordHash2`, `noneToken!`,
    /// `password_hash2`. A digit right behind the word (`password1234X`) makes it none.
    private static let placeholderName = try! NSRegularExpression(
        pattern: #"^(?i:passwords?|changeme|example|nullable|null|none)"#
            + #"(?=[A-Z]|[_.][A-Za-z])[A-Za-z0-9_.]*+[?!]*+[,;:)\]}]*+$"#)
    /// A variable, substitution or placeholder inside a value.
    private static let reference = try! NSRegularExpression(
        pattern:
            #"\$\$?+\{[^{}]{0,128}+\}|\$\([^()]{0,128}+\)|\{\{[^{}]{0,128}+\}\}|<[^<>]{0,128}+>"#
            + #"|\$\$?+(?:[A-Z_][A-Z0-9_]*+|[a-z_][a-z0-9_]*+)(?![A-Za-z0-9_])"#)
    /// A word of a phrase that only stands for a value: `%d`, `%1$s`, `%(user)s`, `$DB_USER:`,
    /// `{0}`.
    private static let slotWord = try! NSRegularExpression(
        pattern: #"^[(\["'`]*+(?:%(?:[0-9]{1,2}\$|\([A-Za-z0-9_.]{1,64}+\))?+[-+#0-9.]{0,8}+"#
            + #"(?:l{0,2}+[A-Za-z]|@)"#
            + #"|\$(?:\$?+(?:\{[^{}]{0,128}+\}|[A-Z_][A-Z0-9_]*+|[a-z_][a-z0-9_]*+)|[0-9]{1,2})"#
            + #"|\{\{?+[A-Za-z0-9_.]{0,64}+\}\}?+|#\{[^{}]{0,128}+\}|\\\([^()]{0,128}+\))"#
            + #"[.,;:!?)\]}>"'`\\…]*+$"#)
    /// A call on something: `.name(`.
    private static let memberCall = try! NSRegularExpression(
        pattern: #"\.[A-Za-z_][A-Za-z0-9_]{0,128}+\("#)
    /// A `)` that runs straight into a word, which code does not write.
    private static let parenthesisInWord = try! NSRegularExpression(pattern: #"\)[A-Za-z0-9]"#)
    /// The start of a markup tag, up to the end of its name.
    private static let openingTag = try! NSRegularExpression(
        pattern: #"^<[A-Za-z][A-Za-z0-9:._\-]{0,64}+(?=>|\s)"#)
    /// How far on its line the closing tag of markup is looked for.
    private static let markupReach = 512
    /// What may follow a placeholder without being part of a value.
    private static let trailingPunctuation: Set<Character> = [
        ".", ",", ";", ":", "!", "?", ")", "]", "}", ">", "\"", "'", "`", "\\",
    ]
    /// A rest behind a bracket placeholder that starts like this is the code around it.
    private static let restStarts: Set<Character> = ["&", "|", "<", ">", ")", "]", "}"]
    private static let brackets: [(open: String, close: Character, nesting: Character?)] = [
        ("${", "}", "{"), ("$${", "}", "{"), ("$(", ")", "("), ("{{", "}", "{"), ("<", ">", nil),
    ]
    /// How far a placeholder with spaces in it is followed on its line.
    private static let openPlaceholderReach = 256

    /// A key/value hint only counts when the value is not a placeholder, a call or an identifier.
    static func looksLikeSecretValue(_ value: Substring) -> Bool {
        if isPlaceholder(value) || looksLikeCode(value) { return false }
        if isMemberAccess(value) || isVariablePath(value) { return false }
        if isPlaceholderName(value) || isComposedOfReferences(value) || isMarkup(value) {
            return false
        }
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
        if isSingleQuotedLiteral(value) { return false }
        // Only these characters start a word or variable placeholder.
        if let first = value.first, "$pPcCeEnNyY".contains(first) {
            let text = String(value)
            let pattern = first == "$" ? variablePlaceholder : wordPlaceholder
            if let rest = rest(of: text, behind: pattern) {
                // `$ecret123!` is as likely a password as a variable with punctuation.
                let isEmphasised = first == "$" && rest.contains { $0 == "!" || $0 == "?" }
                if !isEmphasised && rest.allSatisfy(trailingPunctuation.contains)
                    || isURLHost(rest, behind: value)
                {
                    return true
                }
            }
        }
        // Short markers start real passwords too, so less may follow them than a bracket.
        if let first = value.first, "{%#\\".contains(first),
            let rest = rest(of: String(value), behind: templateMarker),
            rest.allSatisfy(trailingPunctuation.contains) || "&<".contains(rest.prefix(1))
                || isURLHost(rest, behind: value)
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
    /// (`a[i]`), an optional or forced step (`a?.b`, `a!.b`) or a forced result of a
    /// `password…` name.
    private static func isMemberAccess(_ value: Substring) -> Bool {
        // What a password could be as well counts as one: a value in quotes, one not named like
        // a variable (`Max.Power!`) or one with digits other than a small index.
        let before = value.base[..<value.startIndex].unicodeScalars.last
        guard value.utf8.contains(where: { "[!?".utf8.contains($0) }),
            let first = value.first, first.isLowercase || "_$@".contains(first),
            before != "\"", before != "'"
        else { return false }
        let text = String(value)
        let range = NSRange(text.startIndex..., in: text)
        guard memberAccess.firstMatch(in: text, range: range) != nil else { return false }
        let withoutIndices = text.replacingOccurrences(
            of: #"\[[0-9]{1,2}\]"#, with: "[]", options: .regularExpression)
        if withoutIndices.contains(where: \.isNumber) { return false }
        if ["[", "?.", "!."].contains(where: text.contains) { return true }
        // A final `!` ends many passwords (`iloveyou.Mom!`), so it marks code only on a name
        // that starts like the placeholder `password`: `passwordController.text!`.
        return text.hasPrefix("password") && text.contains(".")
            && text.reversed().drop { ")}]:".contains($0) }.first == "!"
    }

    /// Markup around a text, as in `<strong>required</strong>`: an opening tag whose closing tag
    /// follows on the same line.
    private static func isMarkup(_ value: Substring) -> Bool {
        guard value.first == "<",
            let match = rest(of: String(value.prefix(80)), behind: openingTag)
        else { return false }
        let name = value.prefix(80).dropLast(match.count).dropFirst()
        let line = value.base[value.startIndex...].prefix(markupReach).prefix { !$0.isNewline }
        return line.contains("</\(name)>")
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

    /// A value with parentheses reads as code. It counts as a password only when a `)` runs
    /// straight into a letter or digit (`Ab3(x)Yz9kq`) and nothing else about it is a call or an
    /// expression.
    static func looksLikeCode(_ value: Substring) -> Bool {
        guard value.utf8.contains(where: { $0 == UInt8(ascii: "(") || $0 == UInt8(ascii: ")") })
        else { return false }
        // `(x)`, `\(x)`, `$(x)`, `[](x)`, `*(x)`.
        if value.drop(while: { "!&*+-~.[]\\$".contains($0) }).first == "(" { return true }
        let text = String(value)
        if ["()", "((", "func("].contains(where: text.contains) { return true }
        let range = NSRange(text.startIndex..., in: text)
        return memberCall.firstMatch(in: text, range: range) != nil
            || parenthesisInWord.firstMatch(in: text, range: range) == nil
    }

    /// The part of the argument of `--password` that is judged. In quotes it is the whole value.
    /// Unquoted, the punctuation of help texts and prose does not count, and a path or a plain
    /// word (`PASSPHRASE`, `command-line`) is nothing to judge.
    static func passwordArgument(_ value: Substring) -> Substring {
        let before = value.base[..<value.startIndex].unicodeScalars.last
        if before == "\"" || before == "'" || isPlaceholder(value) { return value }
        var argument = value.drop { "([".contains($0) }
        while let last = argument.last, ".,;:!?)]}>…".contains(last) { argument.removeLast() }
        let isPath = ["/", "./", "../", "~/"].contains(where: argument.hasPrefix)
        let isWord = argument.allSatisfy { $0.isLetter || "-_/".contains($0) }
        return isPath || isWord ? argument.prefix(0) : argument
    }

    private static func isPlaceholderName(_ value: Substring) -> Bool {
        guard let first = value.first, "pPcCeEnN".contains(first) else { return false }
        return rest(of: String(value), behind: placeholderName) != nil
    }

    /// Nothing but references and the separators between them: `${USER}:${PASS}`, `<id>/<key>`.
    static func isComposedOfReferences(_ value: Substring) -> Bool {
        guard let first = value.first, "$<{".contains(first), !isSingleQuotedLiteral(value) else {
            return false
        }
        let text = String(value)
        // `$ecure$ystem` and `$$ecure$$ystem` are words, not two variables.
        if text.range(of: #"\$[A-Za-z0-9_]+\$\$?[A-Za-z_]"#, options: .regularExpression) != nil {
            return false
        }
        let between = reference.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        return between != text && between.allSatisfy { "-_.:/@,;+=|&\"'\\)]}".contains($0) }
    }

    /// At least one word of a quoted phrase mixes letters with digits or symbols, so prose such
    /// as a label or a hint does not count.
    static func looksLikeSecretPhrase(_ value: Substring) -> Bool {
        guard value.contains(where: \.isWhitespace), !isPlaceholder(value), !isVariablePath(value),
            !isMarkup(value)
        else { return false }
        let words = value.split(whereSeparator: \.isWhitespace)
        // The key/value rule would read a long first word as the whole value, so `$name` there
        // is as likely the start of a passphrase as a variable.
        if let first = words.first, startsWithName(first),
            first.prefix(while: { !",;\"'".contains($0) }).count >= minimumValueLength
        {
            return true
        }
        return words.contains { word in
            if rest(of: String(word), behind: slotWord) != nil { return false }
            let trimmed = word.reversed().drop { trailingPunctuation.contains($0) }
            return trimmed.contains(where: \.isLetter)
                && trimmed.contains { $0.isNumber || "!@#$%^&*+=~".contains($0) }
        }
    }

    /// `$name` or `$$name`, as opposed to `${…}`, `$(…)` and `$1`.
    private static func startsWithName(_ value: Substring) -> Bool {
        guard value.first == "$" else { return false }
        var name = value.dropFirst()
        if name.first == "$" { name = name.dropFirst() }
        return name.first.map { $0.isLetter || $0 == "_" } ?? false
    }

    /// Whether `value` is a `$name` right behind a single quote, which a shell takes literally.
    /// The character behind it tells an opening quote from one that closes a string in front of
    /// a variable, as in `'Bearer '$TOKEN`. The quotes of `IDENTIFIED BY '…'` are SQL, not
    /// shell, so they say nothing.
    private static func isSingleQuotedLiteral(_ value: Substring) -> Bool {
        guard startsWithName(value), value.endIndex < value.base.endIndex,
            "',;\"".contains(value.base[value.endIndex])
        else { return false }
        var before = value.base[..<value.startIndex].unicodeScalars.suffix(32)[...]
        guard before.popLast() == "'" else { return false }
        let statement = String(String.UnicodeScalarView(before)).lowercased()
        return statement.range(
            of: #"identified\s+by\s*[\\']*$"#, options: .regularExpression) == nil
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
