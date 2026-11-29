import Foundation

/// Decides whether the text recognised in an image may be stored and searched. The cost of a
/// mistake is lopsided: a secret in the search index is a leak, an image whose text is not
/// indexed only loses one way to be found. So the check is stricter than the one for copied
/// text. Recognised text is split at line breaks, loses characters and puts look-alikes in their
/// place, so the secret detector also sees the text with the lines joined, the whitespace removed
/// and the dash look-alikes replaced.
public struct ImageTextGuard: Sendable {
    public enum Verdict: Equatable, Sendable {
        /// The text to store; empty when nothing was recognised.
        case allowed(String)
        /// A secret, a credential label with a value, or text an ignore rule of the user matches.
        case withheld
    }

    private static let credentialLabel = try! NSRegularExpression(
        pattern:
            #"(?i)(password|passwort|passwd|kennwort|secret|token|api[ _\-]?key|private key|credential)"#
    )
    private static let dashLookAlikes: [Character: Character] = [
        "\u{2010}": "-", "\u{2011}": "-", "\u{2012}": "-", "\u{2013}": "-", "\u{2014}": "-",
        "\u{2212}": "-",
    ]
    static let longTokenLength = 20
    static let credentialValueLength = 8
    static let entropyThreshold = 3.5

    private let detector: SecretDetector
    private let matchesIgnoreRule: @Sendable (String) -> Bool

    public init(
        detector: SecretDetector = SecretDetector(),
        matchesIgnoreRule: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        self.detector = detector
        self.matchesIgnoreRule = matchesIgnoreRule
    }

    /// A guard that also applies the ignore rules of the user in `control`.
    public init(detector: SecretDetector = SecretDetector(), control: CaptureControl) {
        self.init(detector: detector, matchesIgnoreRule: { control.matchesPattern($0) })
    }

    public func evaluate(lines: [String]) -> Verdict {
        let cleaned = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return .allowed("") }
        let text = cleaned.joined(separator: "\n")
        if matchesIgnoreRule(text) { return .withheld }
        let normalised = cleaned.map(Self.replacingDashLookAlikes)
        for variant in Self.variants(of: cleaned) + Self.variants(of: normalised)
        where detector.containsSecret(in: variant) {
            return .withheld
        }
        let tokens = Self.tokens(of: cleaned)
        if Self.hasLabelledCredential(text: text, tokens: tokens)
            || tokens.contains(where: Self.isLongMixedToken)
        {
            return .withheld
        }
        return .allowed(text)
    }

    private static func variants(of lines: [String]) -> [String] {
        let joined = lines.joined(separator: "\n")
        // Whitespace goes only within a line: removing it across lines would glue running prose
        // into one long token that looks like a key.
        let collapsed = lines.map { $0.filter { !$0.isWhitespace } }.joined(separator: "\n")
        return [joined, lines.joined(), collapsed]
    }

    private static func replacingDashLookAlikes(_ line: String) -> String {
        String(line.map { dashLookAlikes[$0] ?? $0 })
    }

    private static func tokens(of lines: [String]) -> [String] {
        lines.flatMap {
            $0.split(whereSeparator: { $0.isWhitespace || ":=,;\"'()[]{}".contains($0) })
        }
        .map(String.init)
    }

    /// A word such as "password" somewhere in the image and a token with letters and digits
    /// somewhere else: a table or settings screen can put the value far from its label.
    private static func hasLabelledCredential(text: String, tokens: [String]) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        guard credentialLabel.firstMatch(in: text, range: range) != nil else { return false }
        return tokens.contains { $0.count >= credentialValueLength && hasLettersAndDigits($0) }
    }

    private static func isLongMixedToken(_ token: String) -> Bool {
        token.count >= longTokenLength && hasLettersAndDigits(token)
            && entropy(of: token) >= entropyThreshold
    }

    private static func hasLettersAndDigits(_ token: String) -> Bool {
        token.contains(where: \.isLetter) && token.contains(where: \.isNumber)
    }

    /// Shannon entropy in bits per character.
    private static func entropy(of token: String) -> Double {
        let counts = Dictionary(token.map { ($0, 1) }, uniquingKeysWith: +)
        let length = Double(token.count)
        return counts.values.reduce(0) { sum, count in
            let p = Double(count) / length
            return sum - p * log2(p)
        }
    }
}
