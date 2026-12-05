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
        /// The closing quote of a quoted value whose opening quote stays in the text.
        var closing: ClosingQuote?
    }

    /// A redaction that reaches past `index` takes this quote with it, so it has to be written
    /// again behind the placeholder: otherwise the opening quote would pair with a later one.
    struct ClosingQuote {
        let index: String.Index
        let quote: Unicode.Scalar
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
    /// The closing quote of the value the current redaction began with.
    private var redactedClosing: ClosingQuote?
    /// The quote written again behind the placeholder, not yet read.
    private var pendingQuote: Scalar?
    /// Where searched words end, by the string that is open, as it decides that. Values of
    /// overlapping keys end at the same place, which is then not searched for again.
    private var wordRuns: [Unicode.Scalar?: Run] = [:]
    private var lineRun: Run?

    /// A search from anywhere between `from` and `end` ends at `end`.
    private struct Run {
        let from: String.Index
        let end: String.Index

        func covers(_ index: String.Index) -> Bool {
            from <= index && index < end
        }
    }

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
            guard let key = Range(match.range, in: text) else { continue }
            examine(key: key)
        }
        return result
    }

    /// Every key is examined, also one inside an earlier value: its own value may reach further.
    private mutating func examine(key: Range<String.Index>) {
        advanceQuoteState(to: key.upperBound)
        var start = key.upperBound
        var quoteIndex = start
        var quote = quoteScalar(at: start)
        if quote != nil { start = after(start) }
        start = skippingScheme(from: start)
        if quote == nil, let inner = quoteScalar(at: start) {
            quote = inner
            quoteIndex = start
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
        examineQuoted(quote, at: quoteIndex, from: start)
    }

    // MARK: - Quoted values

    private mutating func examineQuoted(
        _ quote: Scalar, at quoteIndex: String.Index, from start: String.Index
    ) {
        let placeholderEnd = placeholderEnd(at: start)
        guard placeholderEnd != nil || !remaindersOnly else { return }
        let closing = closingQuote(quote, from: start)
        let end = closing ?? lineEnd(from: start)
        // An earlier redaction already takes the opening quote. This value then goes with its
        // closing quote, as nothing is left for that quote to close, and with the rest of the
        // word, which belongs to the earlier value.
        let isSwallowed = quoteIndex < redactedUpTo
        let appendedEnd =
            isSwallowed
            ? closing.map { wordEnd(from: after($0)) }
            : closing.flatMap { self.appendedEnd(behind: $0) }
        let valueEnd = appendedEnd ?? end
        guard valueEnd > redactedUpTo else { return }
        let redaction = Value(
            range: start..<valueEnd,
            closing: isSwallowed ? nil : closing.map { ClosingQuote(index: $0, quote: quote) })
        if let placeholderEnd {
            if hasRemainder(behind: placeholderEnd, upTo: end, appendedEnd: appendedEnd) {
                add(redaction)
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
        // A string the earlier redaction would cut in two is redacted whatever it looks like.
        guard
            isSwallowed && !isSeparator(at: start)
                || looksLikeFragment(fragment)
                || (content.unicodeScalars.count >= SecretDetector.minimumValueLength
                    && SecretDetector.looksLikeSecretValue(content))
                || isMatched(from: start, to: end)
        else { return }
        add(redaction)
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

    private mutating func lineEnd(from start: String.Index) -> String.Index {
        if let lineRun, lineRun.covers(start) { return lineRun.end }
        var end = start
        while end < scalars.endIndex, !isLineBreak(scalars[end]) { end = after(end) }
        lineRun = Run(from: start, end: end)
        return end
    }

    /// The end of the text appended behind the closing quote; nil when there is none.
    private mutating func appendedEnd(behind closing: String.Index) -> String.Index? {
        let start = after(closing)
        guard !isSeparator(at: start), !isOpenStringEnd(at: start) else { return nil }
        return wordEnd(from: start)
    }

    /// The next whitespace, or the end of the string that is open. A backslash keeps the quote
    /// behind it from ending that string.
    private mutating func wordEnd(from start: String.Index) -> String.Index {
        if let run = wordRuns[openQuote], run.covers(start) { return run.end }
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
        wordRuns[openQuote] = Run(from: start, end: index)
        return index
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
            guard end > redactedUpTo, placeholderEnd < end,
                !scalars[placeholderEnd..<end].allSatisfy({
                    Self.punctuation.contains($0) || $0.properties.isWhitespace
                })
            else { return }
            let cutEnd = cutStringEnd(at: placeholderEnd, beyond: end) ?? end
            add(Value(range: start..<cutEnd))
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
        guard start < end, end > redactedUpTo else { return }
        if isFragmentAllowed || detector.isAllowed(text[start..<end]) {
            result.allowedValues.append(start..<end)
            return
        }
        add(Value(range: start..<end))
    }

    /// An earlier version could replace a value up to a quote that opens a further string, such
    /// as the one of the next key in `a|token="x y"`. When the string behind a placeholder reaches
    /// past the word on the same line, the remainder ends with it.
    private mutating func cutStringEnd(
        at placeholderEnd: String.Index, beyond end: String.Index
    ) -> String.Index? {
        guard let quote = quoteScalar(at: placeholderEnd), quote != openQuote,
            !isSeparator(at: after(placeholderEnd)),
            let closing = closingQuote(quote, from: after(placeholderEnd)), closing >= end,
            !scalars[end..<closing].contains(where: isLineBreak)
        else { return nil }
        return wordEnd(from: after(closing))
    }

    private mutating func unquotedEnd(
        key: Range<String.Index>, from start: String.Index
    ) -> String.Index {
        takesRestOfLine(key: key) ? restOfLineEnd(from: start) : wordEnd(from: start)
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
        while index < scalars.endIndex, length < SecretDetector.maximumValueLength,
            !endsFragment(scalars[index])
        {
            index = after(index)
            length += 1
        }
        return index
    }

    /// This runs for up to `maximumValueLength` scalars behind every unquoted key, so printable
    /// ASCII is decided by value, without a Unicode property lookup.
    private func endsFragment(_ scalar: Scalar) -> Bool {
        switch scalar {
        case "\"", "'", ",", ";": true
        case "!"..."~": false
        default: scalar.properties.isWhitespace
        }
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

    /// Records a value that reaches beyond every earlier one. The quote state then follows the
    /// text as it reads after redacting: what stands before the value (its opening quote
    /// included) is read, the value itself is not, and reading goes on behind it. So its closing
    /// quote closes the string instead of opening one.
    private mutating func add(_ value: Value) {
        advanceQuoteState(to: value.range.lowerBound)
        // A value starting further on begins a redaction of its own.
        if value.range.lowerBound >= redactedUpTo { redactedClosing = value.closing }
        result.values.append(value)
        redactedUpTo = value.range.upperBound
        quoteCursor = max(quoteCursor, redactedUpTo)
        pendingQuote = redactedClosing.flatMap { redactedUpTo > $0.index ? $0.quote : nil }
    }

    private mutating func advanceQuoteState(to end: String.Index) {
        // Keys inside a redacted value see the string it stands in. The quote written behind the
        // placeholder counts only for what follows the value.
        if let quote = pendingQuote, end > redactedUpTo {
            openQuote = openQuote == quote ? nil : openQuote ?? quote
            pendingQuote = nil
        }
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

    /// A quote right after a letter or digit is an apostrophe (`don't`), not the start of a
    /// string. So is one right after a placeholder, which stands for such text: anonymising again
    /// then reads the line as the first time.
    private func opensString(at index: String.Index) -> Bool {
        guard index > scalars.startIndex else { return true }
        let previous = scalars[scalars.index(before: index)]
        if previous.properties.isAlphabetic || ("0"..."9").contains(previous) { return false }
        return previous != ">"
            || !Self.placeholders.contains {
                scalars[..<index].suffix($0.unicodeScalars.count).elementsEqual($0.unicodeScalars)
            }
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
