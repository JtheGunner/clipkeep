import Foundation

/// Finds credentials in copied text using known token formats, key/value hints and entropy.
/// Pure and deterministic: no I/O, no state.
public struct SecretDetector: Sendable {
    struct Rule: Sendable {
        /// What a captured value has to pass to count.
        enum Check: Sendable {
            /// The pattern alone identifies the secret.
            case none
            /// A value assigned to a credential key.
            case assigned
            /// A value its position marks as a password: anything but a placeholder or a mask.
            case position
            case urlPassword
            case mysqlPassword
            case passwordOption
            case quotedPhrase
        }

        let kind: SecretKind
        let confidence: SecretConfidence
        let pattern: String
        /// Capture groups of which one holds the secret; 0 means the whole match.
        var groups = [0]
        var check = Check.none
        /// Whether the last group is unquoted, so a `)` closing a substitution around the
        /// command is not part of the value.
        var trimsLastGroup = false
        /// Literals every match holds: one of each group. A text without them is not scanned.
        var requiredLiterals: [[String]] = []

        /// Whether the position of the value, not its look, makes it a secret.
        var isPositional: Bool {
            switch check {
            case .position, .urlPassword, .mysqlPassword, .passwordOption: true
            case .none, .assigned, .quotedPhrase: false
            }
        }
    }

    /// Prefix rules must not start inside a longer word ("task-scheduler-…" is not an sk- key).
    private static let boundary = #"(?<![A-Za-z0-9_\-])"#

    // Order matters: the first rule claiming a range wins, so specific prefixes come before
    // the generic ones (sk-ant- before sk-, tokens before positions before keys). Quantifiers
    // are capped so one huge token-like run cannot exhaust ICU's backtracking stack and
    // silently end the scan.
    private static let rules: [Rule] =
        tokenRules + credentialFormRules + [keyValueRule, quotedPhraseRule]

    private static let tokenRules: [Rule] = [
        Rule(
            kind: .privateKey, confidence: .high,
            pattern:
                #"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY(?: BLOCK)?-----(?:[\s\S]{0,16384}?-----END (?:[A-Z0-9]+ )*PRIVATE KEY(?: BLOCK)?-----)?"#
        ),
        Rule(
            kind: .anthropicKey, confidence: .high,
            pattern: boundary + #"sk-ant-[A-Za-z0-9_\-]{20,512}"#),
        Rule(
            kind: .openAIKey, confidence: .high,
            pattern: boundary
                + #"sk-(?=[A-Za-z0-9_\-]*\d)(?:proj-|svcacct-)?[A-Za-z0-9_\-]{20,512}"#),
        Rule(
            kind: .githubToken, confidence: .high,
            pattern: boundary + #"gh[pousr]_[A-Za-z0-9]{36,255}"#),
        Rule(
            kind: .githubToken, confidence: .high,
            pattern: boundary + #"github_pat_[A-Za-z0-9_]{22,255}"#),
        Rule(
            kind: .awsAccessKeyID, confidence: .high,
            pattern: boundary + #"(?:AKIA|ASIA)[A-Z0-9]{16}(?![A-Za-z0-9])"#),
        Rule(
            kind: .slackToken, confidence: .high,
            pattern: boundary + #"xox[abprs]-[A-Za-z0-9\-]{10,255}"#),
        Rule(
            kind: .slackToken, confidence: .high,
            pattern:
                #"https://hooks\.slack\.com/services/T[A-Za-z0-9]+/B[A-Za-z0-9]+/[A-Za-z0-9]{20,64}"#
        ),
        Rule(
            kind: .gitlabToken, confidence: .high,
            pattern: boundary + #"glpat-[A-Za-z0-9_\-]{20,255}"#),
        Rule(
            kind: .stripeKey, confidence: .high,
            pattern: boundary + #"[sr]k_live_[A-Za-z0-9]{16,255}"#),
        Rule(
            kind: .googleAPIKey, confidence: .high,
            pattern: boundary + #"AIza[0-9A-Za-z_\-]{35}(?![A-Za-z0-9_])"#),
        Rule(
            kind: .jwt, confidence: .high,
            pattern:
                boundary
                + #"eyJ[A-Za-z0-9_\-]{8,4096}\.eyJ[A-Za-z0-9_\-]{8,4096}\.[A-Za-z0-9_\-]{8,4096}"#),
    ]

    private static let keyValueRule = Rule(
        kind: .keyValueSecret, confidence: .medium,
        pattern: keywordAssignmentPattern + #"["']?"# + authorizationSchemePattern
            + #"([^\s"',;]{\#(minimumValueLength),\#(maximumValueLength)})"#,
        groups: [1], check: .assigned)

    /// A key that names a credential, up to and including its `:` or `=`. The name may carry a
    /// prefix or suffix (DB_PASSWORD, aws_secret_access_key) because the start is anchored at the
    /// beginning of an identifier-like run, which keeps the scan linear. `SnippetAnonymizer` uses
    /// it as well to find where an assigned value ends.
    static let keywordAssignmentPattern =
        #"(?i)(?<![A-Za-z0-9_\-.])[A-Za-z0-9_\-.]{0,64}?(?:api[_-]?key|secret|token|passw(?:or)?d|passwort|kennwort|authorization|credentials?)[A-Za-z0-9_\-.]{0,32}["']?\s{0,8}[:=]\s{0,8}"#
    /// An optional authorisation scheme between the key and its value.
    static let authorizationSchemePattern = #"(?:(?:bearer|basic|token)\s{1,4})?"#
    /// Length limits of the value the key/value rule captures.
    static let minimumValueLength = 8
    static let maximumValueLength = 512

    private static let compiled: [(Rule, NSRegularExpression)] = rules.map {
        // The patterns are constants covered by tests, so a failure is a programmer error.
        ($0, try! NSRegularExpression(pattern: $0.pattern))
    }

    private static let tokenPattern = try! NSRegularExpression(
        pattern: #"[A-Za-z0-9_+=/\-]{30,4096}"#)
    private static let uuidPattern = try! NSRegularExpression(
        pattern: #"^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$"#)
    private static let integrityPrefix = try! NSRegularExpression(pattern: #"^sha\d{1,3}-"#)
    static let identifierLike = try! NSRegularExpression(
        pattern: #"^[A-Za-z_][A-Za-z0-9_.]*$"#)
    /// A published port, as in `docker run --name mysql -p3306:3306`. Either side may be a
    /// variable: `-p"${DB_PORT}:3306"`.
    private static let portNumber =
        #"(?:\d{1,5}|\$\$?+(?:\{[^{}]{0,64}+\}|[A-Za-z_][A-Za-z0-9_]*+))"#
    private static let portMapping = try! NSRegularExpression(
        pattern: #"^(?:\d{1,3}(?:\.\d{1,3}){3}:)?"# + portNumber + "(?::" + portNumber
            + #"){1,2}(?:/(?:tcp|udp))?$"#)
    private static let hashLengths: Set<Int> = [32, 40, 56, 64, 96, 128]

    /// Minimum Shannon entropy in bits per character for an unknown token.
    private let entropyThreshold: Double
    private let allowedHashes: Set<String>

    /// - Parameter allowedHashes: `ContentHashing.exactHash` of matched values the user marked as
    ///   "not a secret". Hashes are stored instead of the values themselves.
    public init(entropyThreshold: Double = 4.0, allowedHashes: Set<String> = []) {
        self.entropyThreshold = entropyThreshold
        self.allowedHashes = allowedHashes
    }

    private struct Claim {
        let range: Range<String.Index>
        /// `nil` for ranges the user allowed: they still block wider overlapping matches.
        let match: SecretMatch?
    }

    /// All secrets found in `text`, ordered by position. Overlapping findings keep the first rule.
    public func detect(in text: String, includingEntropyTokens: Bool = true) -> [SecretMatch] {
        let whole = NSRange(text.startIndex..., in: text)
        var claims: [Claim] = []
        let literals = LiteralIndex(text)

        for (rule, regex) in Self.compiled where literals.holds(rule.requiredLiterals) {
            var found: [Claim] = []
            var claimIndex = 0
            for result in regex.matches(in: text, range: whole) {
                guard let range = Self.value(of: result, rule: rule, in: text),
                    Self.passes(text[range], check: rule.check)
                else { continue }
                // A password that holds a known token is matched around it, so that no part of
                // it stays unmatched. A value the user allowed stays whole.
                let parts =
                    rule.isPositional && !isAllowed(text[range])
                    ? Self.uncovered(range, by: claims, from: &claimIndex) : [range]
                found += parts.map {
                    claim(kind: rule.kind, confidence: rule.confidence, range: $0, in: text)
                }
            }
            claims = Self.merge(claims, adding: found)
        }

        var tokens: [Claim] = []
        for result in Self.tokenPattern.matches(in: text, range: whole)
        where includingEntropyTokens {
            guard let range = Range(result.range, in: text),
                isHighEntropySecret(text[range], before: text[..<range.lowerBound])
            else { continue }
            tokens.append(
                claim(kind: .highEntropyToken, confidence: .medium, range: range, in: text))
        }
        claims = Self.merge(claims, adding: tokens)

        return claims.compactMap(\.match)
    }

    public func containsSecret(in text: String, includingEntropyTokens: Bool = true) -> Bool {
        !detect(in: text, includingEntropyTokens: includingEntropyTokens).isEmpty
    }

    /// The range of the captured value; nil when no group of the rule took part.
    private static func value(
        of result: NSTextCheckingResult, rule: Rule, in text: String
    ) -> Range<String.Index>? {
        for group in rule.groups {
            guard let range = Range(result.range(at: group), in: text), !range.isEmpty else {
                continue
            }
            guard rule.trimsLastGroup, group == rule.groups.last else { return range }
            var value = text[range]
            var unopened = value.filter { $0 == ")" }.count - value.filter { $0 == "(" }.count
            while unopened > 0, value.last == ")" {
                value.removeLast()
                unopened -= 1
            }
            return value.isEmpty ? nil : value.startIndex..<value.endIndex
        }
        return nil
    }

    private static func passes(_ value: Substring, check: Rule.Check) -> Bool {
        switch check {
        case .none:
            true
        case .assigned:
            looksLikeSecretValue(value)
        case .position:
            !isPlaceholder(value) && !isComposedOfReferences(value) && !isMask(value)
                && !isConcatenation(value)
        case .urlPassword:
            passes(value, check: .position) && !isPortAndQuery(value)
        case .mysqlPassword:
            passes(value, check: .position) && !matches(portMapping, value)
        case .passwordOption:
            passesPasswordOption(value)
        case .quotedPhrase:
            looksLikeSecretPhrase(value)
        }
    }

    private static func passesPasswordOption(_ value: Substring) -> Bool {
        let argument = passwordArgument(value)
        return argument.count >= minimumValueLength && !argument.hasPrefix("-")
            && !isConcatenation(value) && looksLikeSecretValue(argument)
    }

    private static func matches(_ regex: NSRegularExpression, _ value: Substring) -> Bool {
        let text = String(value)
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// The parts of `range` that no claim holds yet. Calls come with ascending ranges.
    private static func uncovered(
        _ range: Range<String.Index>, by claims: [Claim], from index: inout Int
    ) -> [Range<String.Index>] {
        while index < claims.count, claims[index].range.upperBound <= range.lowerBound {
            index += 1
        }
        var parts: [Range<String.Index>] = []
        var cursor = range.lowerBound
        for claim in claims[index...] {
            guard claim.range.lowerBound < range.upperBound else { break }
            if cursor < claim.range.lowerBound { parts.append(cursor..<claim.range.lowerBound) }
            cursor = max(cursor, claim.range.upperBound)
        }
        if cursor < range.upperBound { parts.append(cursor..<range.upperBound) }
        return parts
    }

    private func claim(
        kind: SecretKind, confidence: SecretConfidence, range: Range<String.Index>, in text: String
    ) -> Claim {
        let allowed = isAllowed(text[range])
        return Claim(
            range: range,
            match: allowed ? nil : SecretMatch(kind: kind, confidence: confidence, range: range))
    }

    /// Whether the user marked exactly this value as "not a secret".
    func isAllowed(_ value: Substring) -> Bool {
        !allowedHashes.isEmpty && allowedHashes.contains(ContentHashing.exactHash(String(value)))
    }

    /// Merges two position-sorted lists in linear time, dropping new claims that overlap an
    /// existing one. Both inputs are sorted and internally non-overlapping.
    private static func merge(_ existing: [Claim], adding new: [Claim]) -> [Claim] {
        guard !new.isEmpty else { return existing }
        var merged: [Claim] = []
        merged.reserveCapacity(existing.count + new.count)
        var i = 0
        for candidate in new {
            while i < existing.count, existing[i].range.upperBound <= candidate.range.lowerBound {
                merged.append(existing[i])
                i += 1
            }
            var j = i
            var overlaps = false
            while j < existing.count, existing[j].range.lowerBound < candidate.range.upperBound {
                overlaps = true
                j += 1
            }
            if !overlaps { merged.append(candidate) }
        }
        merged.append(contentsOf: existing[i...])
        return merged.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    private func isHighEntropySecret(_ token: Substring, before: Substring) -> Bool {
        let value = String(token)
        guard !value.hasPrefix("/"), !before.hasSuffix("base64,") else { return false }
        let range = NSRange(value.startIndex..., in: value)
        guard Self.integrityPrefix.firstMatch(in: value, range: range) == nil else { return false }
        guard !Self.isHashOrIdentifier(value), !Self.isSlug(value) else { return false }
        guard value.contains(where: \.isNumber), value.contains(where: \.isLetter) else {
            return false
        }
        return Self.shannonEntropy(value) >= entropyThreshold
    }

    /// Hex digests (MD5, SHA-1/224/256/384/512), commit IDs and UUIDs are random-looking but
    /// harmless, also when they follow a short label ("build-<sha1>", "Linux-node-<sha256>").
    private static func isHashOrIdentifier(_ value: String) -> Bool {
        let range = NSRange(value.startIndex..., in: value)
        if uuidPattern.firstMatch(in: value, range: range) != nil { return true }
        let segments = value.split(whereSeparator: { $0 == "-" || $0 == "_" })
        let hashes = segments.filter { isHexDigest($0) }
        guard !hashes.isEmpty else { return false }
        return segments.filter { !isHexDigest($0) }.allSatisfy { $0.count <= 12 }
    }

    private static func isHexDigest(_ segment: Substring) -> Bool {
        segment.allSatisfy(\.isHexDigit)
            && (hashLengths.contains(segment.count) || segment.count >= 40)
    }

    /// Many short, mostly alphabetic segments read like a URL slug or branch name, not a key.
    private static func isSlug(_ value: String) -> Bool {
        let segments = value.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == "/" })
        guard segments.count >= 4, segments.allSatisfy({ $0.count <= 14 }) else { return false }
        let wordLike = segments.filter { $0.allSatisfy(\.isLetter) }.count
        return Double(wordLike) / Double(segments.count) >= 0.7
    }

    static func shannonEntropy(_ value: String) -> Double {
        let counts = value.reduce(into: [Character: Int]()) { $0[$1, default: 0] += 1 }
        let length = Double(value.count)
        return counts.values.reduce(0) { sum, count in
            let probability = Double(count) / length
            return sum - probability * log2(probability)
        }
    }
}
