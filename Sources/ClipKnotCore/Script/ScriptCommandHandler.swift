import ClipKnotWire
import Foundation

/// Answers the requests of the scriptable interface. Errors are reported as fixed codes only;
/// a reply never carries a query, a filter body or the description of an underlying error.
public struct ScriptCommandHandler: Sendable {
    /// Longest preview of an entry in a search reply, in characters.
    static let previewCharacterLimit = 200

    private let search: SearchService
    private let filters: @Sendable () throws -> [CustomFilter]
    private let reader: ScriptEntryReader
    private let pipeline: CapturePipeline
    private let clipboard: any ScriptClipboard
    private let detector: SecretDetector
    private let isException: @Sendable (String) -> Bool
    private let onCopied: @Sendable (CopiedItem) -> Void

    /// How many times the requested number of search hits is fetched, to make up for dropped ones.
    private static let overFetchFactor = 3

    /// - Parameters:
    ///   - detector: re-checks stored text, because older rows or newer detector rules may catch
    ///     what the capture did not. The exporters do the same.
    ///   - isException: whether the user declared a text "not a secret"; the detector's verdict
    ///     is then ignored for that text.
    ///   - onCopied: told after a `copy` request really wrote to the clipboard.
    public init(
        database: Database, search: SearchService,
        filters: @escaping @Sendable () throws -> [CustomFilter], pipeline: CapturePipeline,
        clipboard: any ScriptClipboard, detector: SecretDetector = SecretDetector(),
        isException: @escaping @Sendable (String) -> Bool = { _ in false },
        onCopied: @escaping @Sendable (CopiedItem) -> Void = { _ in }
    ) {
        self.detector = detector
        self.isException = isException
        self.onCopied = onCopied
        self.search = search
        self.filters = filters
        self.reader = ScriptEntryReader(database: database)
        self.pipeline = pipeline
        self.clipboard = clipboard
    }

    public func handle(_ request: ScriptRequest) -> ScriptReply {
        switch request {
        case .search(let query, let kind, let limit):
            return searchEntries(query: query, kind: kind, limit: limit)
        case .get(let id, let filter):
            switch readableText(forID: id, filterName: filter) {
            case .success(let text, _): return .text(text)
            case .failure(let code): return .failure(code)
            }
        case .filters:
            return listFilters()
        case .add(let text):
            return addEntry(text)
        case .copy(let id, let filter):
            return copyEntry(id: id, filterName: filter)
        }
    }

    /// Stores text through the capture pipeline, so every rule of the clipboard watcher applies.
    /// The pasteboard is not touched, and a refusal names its reason only, never the text.
    private func addEntry(_ text: String) -> ScriptReply {
        guard !text.isEmpty else { return .failure(.invalidArgument) }
        guard text.utf8.count <= ScriptLimits.maximumTextBytes else { return .failure(.tooLarge) }
        let snapshot = PasteboardSnapshot(changeCount: 0, text: text)
        do {
            switch try pipeline.process(snapshot, source: CopyContext()) {
            case .recorded(let recorded):
                return .added(id: recorded.contentID, isDuplicate: !recorded.isNewContent)
            case .skipped(let reason):
                return .notStored(reason: reason.rawValue)
            }
        } catch {
            return .failure(.invalidArgument)
        }
    }

    private func copyEntry(id: Int64, filterName: String?) -> ScriptReply {
        switch readableText(forID: id, filterName: filterName) {
        case .success(let text, let kind):
            guard clipboard.write(text) else { return .failure(.invalidArgument) }
            onCopied(.entry(kind))
            return .copied
        case .failure(let code):
            return .failure(code)
        }
    }

    private func searchEntries(query: String, kind: String?, limit: Int) -> ScriptReply {
        if let kind, !ContentKind.allCases.contains(where: { $0.rawValue == kind }) {
            return .failure(.invalidArgument)
        }
        let clamped = min(max(limit, 1), ScriptLimits.maximumSearchLimit)
        // Hits are dropped after the search, so a few more are fetched (bounded) to fill the limit.
        let fetchLimit = min(
            clamped * Self.overFetchFactor, ScriptLimits.maximumSearchLimit * Self.overFetchFactor)
        do {
            let hits = try search.search(query, filter: SearchFilter(kind: kind, limit: fetchLimit))
            let visible = hits.filter { isListable(kind: $0.kind, text: $0.text) }.prefix(clamped)
            return .entries(
                visible.map {
                    ScriptEntry(
                        id: $0.contentID, kind: $0.kind, copiedAt: $0.lastCopiedAt,
                        preview: String($0.text.prefix(Self.previewCharacterLimit)))
                })
        } catch {
            return .failure(.invalidArgument)
        }
    }

    /// Whether a search hit may be listed. Text the detector flags and entries of an unknown kind
    /// are left out entirely, not just redacted: they stay in the full-text index, so a placeholder
    /// would still let queries tell whether they match. A parked secret is listed with its fixed
    /// placeholder text.
    private func isListable(kind: String, text: String) -> Bool {
        guard ContentKind(rawValue: kind) != nil else { return false }
        return !isFlagged(text)
    }

    /// Whether the detector flags the text and the user has not declared it "not a secret".
    private func isFlagged(_ text: String) -> Bool {
        detector.containsSecret(in: text) && !isException(text)
    }

    private enum Readable {
        case success(String, kind: ContentKind?)
        case failure(ScriptErrorCode)
    }

    /// The text of a stored entry after the optional named filter, or the code of the refusal.
    /// Secret and image entries are never readable, nor is text the detector flags, before or
    /// after the filter. An entry of an unknown kind is refused as well.
    private func readableText(forID id: Int64, filterName: String?) -> Readable {
        guard id > 0 else { return .failure(.invalidArgument) }

        let filter: CustomFilter?
        do {
            filter = try filterName.map(namedFilter)
        } catch {
            return .failure(.invalidArgument)
        }

        let entry: (kind: ContentKind?, text: String)?
        do {
            entry = try reader.text(forID: id)
        } catch {
            return .failure(.invalidArgument)
        }
        guard let entry else { return .failure(.notFound) }
        switch entry.kind {
        case .secret: return .failure(.secret)
        case .image, nil: return .failure(.invalidArgument)
        default: break
        }
        guard !isFlagged(entry.text) else { return .failure(.secret) }

        var result = entry.text
        if let filter {
            do {
                result = try filter.apply(to: result)
            } catch CustomFilterError.outputTooLarge, CustomFilterError.inputTooLarge {
                return .failure(.tooLarge)
            } catch {
                return .failure(.invalidArgument)
            }
        }
        guard result.utf8.count <= ScriptLimits.maximumTextBytes else {
            return .failure(.tooLarge)
        }
        guard !isFlagged(result) else { return .failure(.secret) }
        return .success(result, kind: entry.kind)
    }

    private func listFilters() -> ScriptReply {
        do {
            return .filters(try filters().map(\.name))
        } catch {
            return .failure(.invalidArgument)
        }
    }

    private func namedFilter(_ name: String) throws -> CustomFilter {
        guard let filter = try filters().first(where: { $0.name == name }) else {
            throw CustomFilterError.notFound
        }
        return filter
    }
}
