import Foundation

/// Replaces every secret in a snippet with a placeholder named after its kind, so a stored
/// snippet stays readable (`DB_PASSWORD=<VALUE>`) without keeping the value anywhere. Where a
/// value behind a credential keyword ends is decided by `AssignedValueScanner`.
public struct SnippetAnonymizer: Sendable {
    /// The detector's token pattern includes `=`, so `NAME=value` can arrive as one
    /// high-entropy match. The name is kept only when it reads like a variable name: upper-case
    /// (`BUILD_SEED`) or lower-case snake case (`build_seed`). Anything else, such as the body of
    /// a base64 value with `==` padding, is redacted whole.
    private static let variableName = try! NSRegularExpression(
        pattern: #"^(?:[A-Z][A-Z0-9_]{0,63}|[a-z][a-z0-9]{0,31}(?:_[a-z0-9]{1,31}){0,7})$"#)
    /// The part after `NAME=` must be long enough to be the secret itself.
    private static let minimumAssignedValueLength = 16
    private static let maximumPasses = 8

    private let detector: SecretDetector

    public init(detector: SecretDetector = SecretDetector()) {
        self.detector = detector
    }

    /// Replaces the detector's matches and the whole value behind every credential keyword, so no
    /// part of a recognised secret stays readable. Anonymising the result again changes nothing.
    public func anonymize(_ text: String) -> String {
        Self.settled(text, by: redacted)
    }

    /// A redaction can make what is left read as a secret, for example by removing the
    /// parenthesis that made a value look like a call. So the pass repeats until it changes
    /// nothing; the limit only bounds the work on contrived text.
    private static func settled(_ text: String, by pass: (String) -> String) -> String {
        var current = text
        for _ in 0..<maximumPasses {
            let next = pass(current)
            if next == current { break }
            current = next
        }
        return current
    }

    private func redacted(_ text: String) -> String {
        let matches = detector.detect(in: text).map {
            Redaction(
                range: Self.redactedRange(of: $0, in: text),
                placeholder: Self.placeholder(for: $0.kind), isKeyValue: $0.kind == .keyValueSecret)
        }
        let scan = AssignedValueScanner(
            text: text, detector: detector, matchedRanges: matches.map(\.range)
        ).scan()
        // A value the user allowed stays whole, also where the key/value rule only saw its start.
        let kept = Self.removing(matches, inside: scan.allowedValues)
        return Self.applying(kept + scan.values.map(Redaction.init), to: text)
    }

    /// Cleans what an earlier version left behind: a placeholder followed by the rest of the
    /// value it stood for (`<VALUE>;rest`). Nothing else is redacted.
    ///
    /// - Parameter ignoringPlaceholderCase: for topics, which are stored in lower case.
    public func removingRemainders(
        from text: String, ignoringPlaceholderCase: Bool = false
    ) -> String {
        Self.settled(text) { current in
            let scan = AssignedValueScanner(
                text: current, detector: detector, remaindersOnly: true,
                ignoringPlaceholderCase: ignoringPlaceholderCase
            ).scan()
            return Self.applying(scan.values.map(Redaction.init), to: current)
        }
    }

    private struct Redaction {
        let range: Range<String.Index>
        /// The specific placeholder of a detector match; nil for an assigned value.
        let placeholder: String?
        var isKeyValue = false
        var closing: AssignedValueScanner.ClosingQuote?

        init(range: Range<String.Index>, placeholder: String, isKeyValue: Bool) {
            self.range = range
            self.placeholder = placeholder
            self.isKeyValue = isKeyValue
        }

        init(_ value: AssignedValueScanner.Value) {
            range = value.range
            placeholder = nil
            closing = value.closing
        }
    }

    /// Drops key/value matches that lie inside one of `ranges`; both are ordered by position.
    private static func removing(
        _ matches: [Redaction], inside ranges: [Range<String.Index>]
    ) -> [Redaction] {
        guard !ranges.isEmpty else { return matches }
        var index = 0
        return matches.filter { match in
            while index < ranges.count, ranges[index].upperBound <= match.range.lowerBound {
                index += 1
            }
            guard match.isKeyValue, index < ranges.count else { return true }
            return match.range.lowerBound < ranges[index].lowerBound
                || match.range.upperBound > ranges[index].upperBound
        }
    }

    /// Overlapping redactions become one. It gets a detector match's own placeholder when that
    /// match covers all of it, otherwise the generic one.
    private static func applying(_ redactions: [Redaction], to text: String) -> String {
        guard !redactions.isEmpty else { return text }
        let ordered = redactions.sorted { $0.range.lowerBound < $1.range.lowerBound }
        let scalars = text.unicodeScalars
        var result = String.UnicodeScalarView()
        var cursor = text.startIndex
        var index = 0
        while index < ordered.count {
            let first = index
            var upperBound = ordered[index].range.upperBound
            index += 1
            while index < ordered.count, ordered[index].range.lowerBound < upperBound {
                upperBound = max(upperBound, ordered[index].range.upperBound)
                index += 1
            }
            let union = ordered[first].range.lowerBound..<upperBound
            let overlapping = ordered[first..<index]
            let covering = overlapping.first { $0.placeholder != nil && $0.range == union }
            let replacement = covering?.placeholder ?? placeholder(for: .keyValueSecret)
            result.append(contentsOf: scalars[cursor..<union.lowerBound])
            result.append(contentsOf: replacement.unicodeScalars)
            // A closing quote the redaction takes is written again for its opening quote.
            if let closing = overlapping.lazy.compactMap(\.closing).first,
                closing.index < upperBound
            {
                result.append(closing.quote)
            }
            cursor = upperBound
        }
        result.append(contentsOf: scalars[cursor...])
        return String(result)
    }

    /// The whole match, except that a plausible `NAME=` before a high-entropy value is kept.
    /// Every doubtful case redacts the whole match, so no part of a secret can stay readable.
    private static func redactedRange(of match: SecretMatch, in text: String)
        -> Range<String.Index>
    {
        guard match.kind == .highEntropyToken else { return match.range }
        let token = text[match.range]
        guard let equals = token.firstIndex(of: "=") else { return match.range }
        let name = String(token[..<equals])
        let value = token[token.index(after: equals)...]
        let isVariableName =
            variableName.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
        guard isVariableName, value.count >= minimumAssignedValueLength,
            value.contains(where: { $0 != "=" })
        else { return match.range }
        return value.startIndex..<match.range.upperBound
    }

    static func placeholder(for kind: SecretKind) -> String {
        switch kind {
        case .openAIKey: "<OPENAI_API_KEY>"
        case .anthropicKey: "<ANTHROPIC_API_KEY>"
        case .githubToken: "<GITHUB_TOKEN>"
        case .awsAccessKeyID: "<AWS_ACCESS_KEY_ID>"
        case .slackToken: "<SLACK_TOKEN>"
        case .gitlabToken: "<GITLAB_TOKEN>"
        case .stripeKey: "<STRIPE_KEY>"
        case .googleAPIKey: "<GOOGLE_API_KEY>"
        case .jwt: "<JWT>"
        case .privateKey: "<PRIVATE_KEY>"
        case .keyValueSecret: "<VALUE>"
        case .highEntropyToken: "<TOKEN>"
        }
    }
}
