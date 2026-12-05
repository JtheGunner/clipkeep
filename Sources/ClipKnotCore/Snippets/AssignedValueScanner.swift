import Foundation

/// Finds the whole value assigned to a credential keyword. The detector's key/value rule stops at
/// the first space, `;`, `,` or quote, which is enough to flag a text but would leave the rest of
/// a password readable in a snippet.
///
/// - A quoted value ends at the matching unescaped quote (SQL's `''` included), across lines.
///   Text appended without a separator belongs to it. Unterminated, it ends with its line.
/// - An unquoted value ends at the next whitespace. A quote that closes a string opened before
///   the key stays. Behind a key at the start of a line with `:` or ` = ` (YAML, INI) the value is
///   the rest of the line, without a ` #` comment.
///
/// One forward pass over the keywords; keys inside a redacted value are not looked at again.
struct AssignedValueScanner {
    struct Value {
        let range: Range<String.Index>
        /// The quote to write after the placeholder, when `range` takes the closing quote with it.
        let closingQuote: String
    }

    struct Result {
        var values: [Value] = []
        /// Whole values the user marked as "not a secret".
        var allowedValues: [Range<String.Index>] = []
    }

    private typealias Scalar = Unicode.Scalar

    private static let assignment = try! NSRegularExpression(
        pattern: SecretDetector.keywordAssignmentPattern)
    private static let scheme = try! NSRegularExpression(
        pattern: "(?i)" + SecretDetector.authorizationSchemePattern)
    private static let placeholders = SecretKind.allCases.map(SnippetAnonymizer.placeholder)
    private static let separators: Set<Scalar> = [";", ",", "&", "|", ")", "]", "}", "<", ">"]
    /// What may follow a placeholder without being a leftover of the value.
    private static let punctuation: Set<Scalar> = [
        ";", ",", "&", "|", ")", "]", "}", "\"", "'", "\\",
    ]

    private let text: String
    private let scalars: String.UnicodeScalarView
    private let detector: SecretDetector
    /// The detector's redacted ranges, ordered by position and not overlapping.
    private let matchedRanges: [Range<String.Index>]
    private let remaindersOnly: Bool
    private let ignoringPlaceholderCase: Bool

    private var result = Result()
    private var matchIndex = 0
    /// The quote of the string that is open at `quoteCursor`, if any. Reset at every line break.
    private var openQuote: Scalar?
    private var quoteCursor: String.Index
    private var redactedUpTo: String.Index
    /// From these positions on there is no closing quote, so it is not searched for again.
    private var unterminatedFrom: [Scalar: String.Index] = [:]

    init(
        text: String, detector: SecretDetector, matchedRanges: [Range<String.Index>] = [],
        remaindersOnly: Bool = false, ignoringPlaceholderCase: Bool = false
    ) {
        self.text = text
        scalars = text.unicodeScalars
        self.detector = detector
        self.matchedRanges = matchedRanges
        self.remaindersOnly = remaindersOnly
        self.ignoringPlaceholderCase = ignoringPlaceholderCase
        quoteCursor = text.startIndex
        redactedUpTo = text.startIndex
    }

    consuming func scan() -> Result {
        let whole = NSRange(text.startIndex..., in: text)
        for match in Self.assignment.matches(in: text, range: whole) {
            guard let key = Range(match.range, in: text), key.lowerBound >= redactedUpTo,
                key.upperBound >= quoteCursor
            else { continue }
            examine(key: key)
        }
        return result
    }

    private mutating func examine(key: Range<String.Index>) {
        advanceQuoteState(to: key.upperBound)
        var start = key.upperBound
        var quote = quoteScalar(at: start)
        if quote != nil { start = after(start) }
        start = skippingScheme(from: start)
        if quote == nil, let inner = quoteScalar(at: start) {
            quote = inner
            start = after(start)
        }
        guard let quote else {
            examineUnquoted(key: key, from: start)
            return
        }
        // Inside a string, its own quote right behind the key closes it: there is no value.
        if quote == openQuote, endsString(at: start) { return }
        // The same for a quote inside a string: `grep 'password="' file`.
        if isOpenStringEnd(at: start) { return }
        examineQuoted(quote, from: start)
    }

    // MARK: - Quoted values

    private mutating func examineQuoted(_ quote: Scalar, from start: String.Index) {
        let placeholderEnd = placeholderEnd(at: start)
        guard placeholderEnd != nil || !remaindersOnly else { return }
        let closing = closingQuote(quote, from: start)
        let end = closing ?? lineEnd(from: start)
        if let placeholderEnd {
            let appendedEnd = closing.flatMap { self.appendedEnd(behind: $0) }
            if hasRemainder(behind: placeholderEnd, upTo: end, appendedEnd: appendedEnd) {
                redact(from: start, to: end, appendedEnd: appendedEnd, quote: quote)
            }
            return
        }
        guard start < end else { return }
        let content = text[start..<end]
        let fragment = text[start..<fragmentEnd(from: start)]
        if detector.isAllowed(fragment) || detector.isAllowed(content) {
            result.allowedValues.append(start..<end)
            return
        }
        guard
            looksLikeFragment(fragment)
                || (content.unicodeScalars.count >= SecretDetector.minimumValueLength
                    && SecretDetector.looksLikeSecretValue(content))
                || isMatched(from: start, to: end)
        else { return }
        // Read only now: appended text may reach far, and a value that stays is not redacted.
        let appendedEnd = closing.flatMap { self.appendedEnd(behind: $0) }
        redact(from: start, to: end, appendedEnd: appendedEnd, quote: quote)
    }

    private func hasRemainder(
        behind placeholderEnd: String.Index, upTo end: String.Index, appendedEnd: String.Index?
    ) -> Bool {
        if placeholderEnd < end,
            !scalars[placeholderEnd..<end].allSatisfy(\.properties.isWhitespace)
        {
            return true
        }
        guard let appendedEnd else { return false }
        return !scalars[after(end)..<appendedEnd].allSatisfy {
            Self.punctuation.contains($0) || $0 == "." || $0 == ":"
        }
    }

    private mutating func redact(
        from start: String.Index, to end: String.Index, appendedEnd: String.Index?, quote: Scalar
    ) {
        add(
            start..<(appendedEnd ?? end),
            closingQuote: appendedEnd == nil ? "" : String(Character(quote)))
    }

    private func lineEnd(from start: String.Index) -> String.Index {
        var end = start
        while end < scalars.endIndex, !isLineBreak(scalars[end]) { end = after(end) }
        return end
    }

    /// The end of the text appended behind the closing quote; nil when there is none.
    private func appendedEnd(behind closing: String.Index) -> String.Index? {
        var end = after(closing)
        guard !isSeparator(at: end), !isOpenStringEnd(at: end) else { return nil }
        while end < scalars.endIndex, !scalars[end].properties.isWhitespace,
            !isOpenStringEnd(at: end)
        {
            end = after(end)
        }
        return end
    }

    private mutating func closingQuote(_ quote: Scalar, from start: String.Index) -> String.Index? {
        // An empty string closes at once, whatever was found further up.
        if start < scalars.endIndex, scalars[start] == quote, isSeparator(at: after(start)) {
            return start
        }
        if let known = unterminatedFrom[quote], start >= known { return nil }
        var index = start
        while index < scalars.endIndex {
            let scalar = scalars[index]
            let next = after(index)
            if scalar == "\\" {
                index = after(next)
                continue
            }
            if scalar == quote {
                // SQL writes a quote inside a string twice.
                guard quote == "'", next < scalars.endIndex, scalars[next] == quote else {
                    return index
                }
                index = after(next)
                continue
            }
            index = next
        }
        unterminatedFrom[quote] = start
        return nil
    }

    // MARK: - Unquoted values

    private mutating func examineUnquoted(key: Range<String.Index>, from start: String.Index) {
        if let placeholderEnd = placeholderEnd(at: start) {
            let end = unquotedEnd(key: key, from: start)
            guard placeholderEnd < end,
                !scalars[placeholderEnd..<end].allSatisfy({
                    Self.punctuation.contains($0) || $0.properties.isWhitespace
                })
            else { return }
            add(start..<end, closingQuote: "")
            return
        }
        guard !remaindersOnly else { return }
        // Only a value whose first fragment is already recognised is extended. The fragment is
        // judged first, so a long run of keys is not read to its end over and over.
        let fragmentEnd = fragmentEnd(from: start)
        let fragment = text[start..<fragmentEnd]
        let isFragmentAllowed = detector.isAllowed(fragment)
        guard
            isFragmentAllowed || looksLikeFragment(fragment)
                || isMatched(from: start, to: fragmentEnd)
        else { return }
        let end = unquotedEnd(key: key, from: start)
        guard start < end else { return }
        if isFragmentAllowed || detector.isAllowed(text[start..<end]) {
            result.allowedValues.append(start..<end)
            return
        }
        add(start..<end, closingQuote: "")
    }

    private func unquotedEnd(key: Range<String.Index>, from start: String.Index) -> String.Index {
        if takesRestOfLine(key: key) { return restOfLineEnd(from: start) }
        var index = start
        while index < scalars.endIndex, !scalars[index].properties.isWhitespace,
            !isOpenStringEnd(at: index)
        {
            let next = after(index)
            if scalars[index] == "\\", next < scalars.endIndex,
                !scalars[next].properties.isWhitespace
            {
                index = after(next)
            } else {
                index = next
            }
        }
        return index
    }

    /// Whether the key stands at the start of its line (only indentation or `- ` before it) and
    /// is followed by `:` or ` = `, as in YAML and INI.
    private func takesRestOfLine(key: Range<String.Index>) -> Bool {
        var index = key.lowerBound
        while index > scalars.startIndex {
            let previous = scalars.index(before: index)
            let scalar = scalars[previous]
            if isLineBreak(scalar) { break }
            guard scalar == " " || scalar == "\t" || (scalar == "-" && scalars[index] == " ")
            else { return false }
            index = previous
        }
        var separator = scalars.index(before: key.upperBound)
        while separator > key.lowerBound, scalars[separator].properties.isWhitespace {
            separator = scalars.index(before: separator)
        }
        if scalars[separator] == ":" { return true }
        let next = after(separator)
        return next < key.upperBound && scalars[next].properties.isWhitespace
            && scalars[scalars.index(before: separator)].properties.isWhitespace
    }

    /// The end of the line without trailing whitespace and without a ` #` comment.
    private func restOfLineEnd(from start: String.Index) -> String.Index {
        var index = start
        var end = start
        var followsSpace =
            start > scalars.startIndex
            && scalars[scalars.index(before: start)].properties.isWhitespace
        while index < scalars.endIndex, !isLineBreak(scalars[index]) {
            let scalar = scalars[index]
            if scalar == "#", followsSpace { break }
            followsSpace = scalar.properties.isWhitespace
            index = after(index)
            if !followsSpace { end = index }
        }
        return end
    }

    // MARK: - Judging

    /// The end of what the detector's key/value rule would capture at `start`.
    private func fragmentEnd(from start: String.Index) -> String.Index {
        var index = start
        var length = 0
        while index < scalars.endIndex, length < SecretDetector.maximumValueLength {
            let scalar = scalars[index]
            if scalar.properties.isWhitespace || "\"',;".unicodeScalars.contains(scalar) { break }
            index = after(index)
            length += 1
        }
        return index
    }

    private func looksLikeFragment(_ fragment: Substring) -> Bool {
        fragment.unicodeScalars.count >= SecretDetector.minimumValueLength
            && SecretDetector.looksLikeSecretValue(fragment)
    }

    /// Whether a detector match overlaps `start..<end`. Calls come with ascending `start`.
    private mutating func isMatched(from start: String.Index, to end: String.Index) -> Bool {
        while matchIndex < matchedRanges.count, matchedRanges[matchIndex].upperBound <= start {
            matchIndex += 1
        }
        return matchIndex < matchedRanges.count && matchedRanges[matchIndex].lowerBound < end
    }

    private func placeholderEnd(at start: String.Index) -> String.Index? {
        guard start < scalars.endIndex, scalars[start] == "<" else { return nil }
        for placeholder in Self.placeholders {
            var index = start
            let matches = placeholder.unicodeScalars.allSatisfy { expected in
                guard index < scalars.endIndex else { return false }
                let actual = scalars[index]
                index = after(index)
                if actual == expected { return true }
                return ignoringPlaceholderCase
                    && actual.properties.lowercaseMapping == expected.properties.lowercaseMapping
            }
            if matches { return index }
        }
        return nil
    }

    // MARK: - Reading

    private mutating func add(_ range: Range<String.Index>, closingQuote: String) {
        result.values.append(Value(range: range, closingQuote: closingQuote))
        redactedUpTo = range.upperBound
        // What is redacted does not open or close a string for the keys behind it.
        quoteCursor = range.upperBound
    }

    private mutating func advanceQuoteState(to end: String.Index) {
        while quoteCursor < end {
            let scalar = scalars[quoteCursor]
            let next = after(quoteCursor)
            if isLineBreak(scalar) {
                openQuote = nil
            } else if scalar == "\\", openQuote != "'", next < end, !isLineBreak(scalars[next]) {
                quoteCursor = after(next)
                continue
            } else if let open = openQuote {
                if scalar == open { openQuote = nil }
            } else if scalar == "\"" || scalar == "'", opensString(at: quoteCursor) {
                openQuote = scalar
            }
            quoteCursor = next
        }
    }

    /// A quote right after a letter or digit is an apostrophe (`don't`), not the start of a string.
    private func opensString(at index: String.Index) -> Bool {
        guard index > scalars.startIndex else { return true }
        let previous = scalars[scalars.index(before: index)]
        return !(previous.properties.isAlphabetic || ("0"..."9").contains(previous))
    }

    private func skippingScheme(from start: String.Index) -> String.Index {
        let range = NSRange(start..<text.endIndex, in: text)
        guard let match = Self.scheme.firstMatch(in: text, options: .anchored, range: range),
            let found = Range(match.range, in: text)
        else { return start }
        return found.upperBound
    }

    private func quoteScalar(at index: String.Index) -> Scalar? {
        guard index < scalars.endIndex else { return nil }
        let scalar = scalars[index]
        return scalar == "\"" || scalar == "'" ? scalar : nil
    }

    private func after(_ index: String.Index) -> String.Index {
        index < scalars.endIndex ? scalars.index(after: index) : index
    }

    private func isLineBreak(_ scalar: Scalar) -> Bool {
        scalar == "\n" || scalar == "\r"
    }

    /// Whether nothing, whitespace or a character that ends a word in code stands at `index`.
    private func isSeparator(at index: String.Index) -> Bool {
        guard index < scalars.endIndex else { return true }
        let scalar = scalars[index]
        if scalar.properties.isWhitespace || Self.separators.contains(scalar) { return true }
        let next = after(index)
        if scalar == "/" { return next < scalars.endIndex && scalars[next] == ">" }
        // A line continuation.
        if scalar == "\\" {
            return next == scalars.endIndex || scalars[next].properties.isWhitespace
        }
        return false
    }

    /// Whether the string that was open before the key ends right at `index`.
    private func isOpenStringEnd(at index: String.Index) -> Bool {
        guard let openQuote, index < scalars.endIndex, scalars[index] == openQuote else {
            return false
        }
        return isSeparator(at: after(index))
    }

    /// Whether what follows a string's closing quote reads like code around a string.
    private func endsString(at index: String.Index) -> Bool {
        isSeparator(at: index) || "\"'+.:".unicodeScalars.contains(scalars[index])
    }
}
