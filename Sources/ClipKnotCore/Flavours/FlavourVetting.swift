import Foundation

/// Decides which rich flavours of a copy may be stored. All or nothing: whatever looks wrong in
/// one flavour (a secret anywhere in the markup, an embedded binary, bytes that are no UTF-8
/// text, a match of an ignore rule) drops every flavour of the copy. The plain text was vetted
/// before, and it is stored either way.
public struct FlavourVetting: Sendable {
    private let detector: SecretDetector
    private let matchesIgnoreRule: @Sendable (String) -> Bool

    public init(
        detector: SecretDetector = SecretDetector(),
        matchesIgnoreRule: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        self.detector = detector
        self.matchesIgnoreRule = matchesIgnoreRule
    }

    /// A vetting that also applies the ignore rules of the user in `control`.
    public init(detector: SecretDetector = SecretDetector(), control: CaptureControl) {
        self.init(detector: detector, matchesIgnoreRule: { control.matchesPattern($0) })
    }

    /// The flavours that may be stored: supported types within the size limit, or none at all.
    public func accepted(_ flavours: [String: Data]) -> [String: Data] {
        let candidates = flavours.filter {
            RichFlavour.supportedTypes.contains($0.key) && !$0.value.isEmpty
                && $0.value.count <= RichFlavour.maximumBytes
        }
        for (type, data) in candidates where !isSafe(data, type: type) { return [:] }
        return candidates
    }

    private func isSafe(_ data: Data, type: String) -> Bool {
        guard let source = String(data: data, encoding: .utf8), !source.contains("\u{0}") else {
            return false
        }
        // Data in the markup (a base64 data URI, an RTF object) hides text from every scan.
        let lowered = source.lowercased()
        if lowered.contains("base64,") || lowered.contains("\\objdata")
            || lowered.contains("\\object")
        {
            return false
        }
        // Variants that still carry the markup are checked for patterns only: an identifier in
        // an attribute is long and random-looking without being a secret.
        var markupVariants = [source]
        var textVariants: [String] = []
        if type == RichFlavour.html {
            let decoded = MarkupText.decodingEntities(source)
            markupVariants.append(decoded)
            // Tags go before the entities in the second pair: `&lt;token&gt;` decodes to something
            // that looks like a tag and would vanish from the first pair.
            textVariants = [
                MarkupText.removingTags(decoded, separator: ""),
                MarkupText.removingTags(decoded, separator: " "),
                MarkupText.decodingEntities(MarkupText.removingTags(source, separator: "")),
                MarkupText.decodingEntities(MarkupText.removingTags(source, separator: " ")),
                MarkupText.commentBodies(decoded),
            ]
        } else {
            // Real documents nest a few dozen levels; a deeper source is built to stress a parser,
            // and the system reader below is not ours to harden.
            guard MarkupText.braceDepth(ofRTF: source) <= RichFlavour.maximumRTFDepth else {
                return false
            }
            textVariants = [MarkupText.plainText(ofRTF: source)]
            if let system = MarkupText.systemText(ofRTF: data) { textVariants.append(system) }
        }
        let everyVariant = markupVariants + textVariants
        if everyVariant.contains(where: matchesIgnoreRule) { return false }
        // The words PRIVATE KEY anywhere are reason enough, and checking for it first keeps the
        // detector away from input made of thousands of headers: its rule for private keys looks
        // up to 16 KB ahead of every header, which adds up to seconds on a megabyte of them.
        if everyVariant.contains(where: { $0.contains("PRIVATE KEY") }) { return false }
        if markupVariants.contains(where: {
            detector.containsSecret(in: $0, includingEntropyTokens: false)
        }) {
            return false
        }
        return !textVariants.contains { detector.containsSecret(in: $0) }
    }
}
