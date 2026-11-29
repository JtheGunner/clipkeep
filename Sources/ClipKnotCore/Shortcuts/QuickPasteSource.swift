import Foundation

/// The clipboard history entries the quick-paste shortcuts work on. "Current" is the newest entry, which
/// is what the clipboard holds after the last copy; "previous" is the one copied before it.
/// Parked-secret placeholders and deleted entries are never offered.
public struct QuickPasteSource: Sendable {
    private let search: SearchService

    public init(database: Database) {
        search = SearchService(database: database)
    }

    public func current() throws -> SearchHit? {
        try newest(skipping: 0)
    }

    public func previous() throws -> SearchHit? {
        try newest(skipping: 1)
    }

    private func newest(skipping count: Int) throws -> SearchHit? {
        let filter = SearchFilter(
            excludedKind: ContentKind.secret.rawValue, limit: count + 1, listingOrder: .recent)
        let hits = try search.search("", filter: filter)
        return hits.count > count ? hits[count] : nil
    }
}
