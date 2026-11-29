import Foundation

public enum SnippetCaptureError: Error, Equatable {
    /// The anonymised text still contained something the detector flags; the snippet was dropped.
    case residualSecret
}

/// Collects code-like copies as snippets while the clipboard history pipeline runs. It never throws and
/// never blocks the clipboard history: failures go to `onError`.
public struct SnippetCapture: Sendable {
    /// Texts up to this many times the filter's byte cap are still anonymised before judging.
    static let sizeSlackFactor = 4

    /// Texts above this many bytes are never read into a snippet: the filter's byte cap plus the
    /// slack. Shared by live capture, promotion and manual creation.
    static var maximumSourceBytes: Int {
        SnippetFilter.Threshold.maximumBytes * sizeSlackFactor
    }

    private let store: SnippetStore
    private let control: SnippetCaptureControl
    private let anonymizer: SnippetAnonymizer
    private let residualDetector: SecretDetector
    private let onError: @Sendable (Error) -> Void

    public init(
        store: SnippetStore, control: SnippetCaptureControl,
        anonymizer: SnippetAnonymizer = SnippetAnonymizer(),
        residualDetector: SecretDetector = SecretDetector(),
        onError: @escaping @Sendable (Error) -> Void
    ) {
        self.residualDetector = residualDetector
        self.store = store
        self.control = control
        self.anonymizer = anonymizer
        self.onError = onError
    }

    /// Secrets are replaced by placeholders before the text is judged or stored, so an
    /// unanonymised secret never reaches the store. `shouldStore` is asked once more right before
    /// the write, so a pause that arrives while the text is being judged still wins.
    public func capture(
        text: String, context: CopyContext, at date: Date,
        shouldStore: @Sendable () -> Bool = { true }
    ) {
        guard control.isEnabled else { return }
        // The secret scan is the costly part, so texts far above the filter's cap skip it. The
        // slack covers anonymising shrinking a text (a private key block becomes a short
        // placeholder); the filter's own cap stays the authority for what is stored.
        guard text.utf8.count <= Self.maximumSourceBytes
        else { return }
        let anonymised = anonymizer.anonymize(text)
        guard let language = SnippetFilter.evaluate(anonymised) else { return }
        // Fail closed: if the detector still finds a secret after anonymising, the redaction
        // missed part of it. The scan only runs for texts the filter accepted (at most its
        // byte cap), so its cost stays bounded. The error carries no content.
        guard !residualDetector.containsSecret(in: anonymised) else {
            onError(SnippetCaptureError.residualSecret)
            return
        }
        guard shouldStore() else { return }
        do {
            _ = try store.add(
                text: anonymised, language: language, origin: .auto, appName: context.appName,
                at: date)
        } catch {
            onError(error)
        }
    }
}
