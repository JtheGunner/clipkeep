import Foundation

/// The palette's suggestion mode. Without a query it lists the suggested entries, then the pinned
/// ones, then the favourites (starred), each entry once. A query searches the whole clipboard
/// history exactly like the history mode.
///
/// Without a query the suggestions are read on the writer on purpose, so this list waits for a
/// running write; a query does not.
public struct SuggestionPaletteSearch: PaletteSource {
    private let search: PaletteSearch
    private let suggestions: PasteSuggestions?
    private let onSuggestionFailure: @Sendable (any Error) -> Void
    private var targetBundleID: String?

    /// - Parameter onSuggestionFailure: told when the suggestions cannot be read; such a failure
    ///   only costs the suggestions, never the pinned entries and favourites.
    public init(
        search: PaletteSearch, suggestions: PasteSuggestions?,
        onSuggestionFailure: @escaping @Sendable (any Error) -> Void = { _ in }
    ) {
        self.search = search
        self.suggestions = suggestions
        self.onSuggestionFailure = onSuggestionFailure
    }

    /// The same source suggesting for a paste into the app `bundleID`.
    public func targeting(_ bundleID: String?) -> SuggestionPaletteSearch {
        var copy = self
        copy.targetBundleID = bundleID
        return copy
    }

    public func rows(for query: String, now: Date = Date()) throws -> [PaletteRow] {
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return try search.rows(for: query, now: now)
        }
        let suggested = suggestedRows(now: now)
        let suggestedIDs = Set(suggested.map(\.contentID))
        let marked = try search.pinnedAndStarredRows(now: now)
        return suggested + marked.filter { !suggestedIDs.contains($0.contentID) }
    }

    private func suggestedRows(now: Date) -> [PaletteRow] {
        guard let suggestions else { return [] }
        do {
            return try suggestions.rows(targetBundleID: targetBundleID, now: now)
        } catch {
            onSuggestionFailure(error)
            return []
        }
    }
}
