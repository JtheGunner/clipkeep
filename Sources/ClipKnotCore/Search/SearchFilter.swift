import Foundation

/// How results without a text query are ordered.
public enum ListingOrder: Sendable, Equatable {
    /// Newest copy first.
    case recent
    /// Most important first (see `RankingService`), newest first among equals.
    case importance
}

/// Narrows a search. Every set field must hold for at least one copy event of an item.
public struct SearchFilter: Sendable, Equatable {
    public var appBundleID: String?
    public var copiedAfter: Date?
    public var copiedBefore: Date?
    public var sessionID: Int64?
    /// Only copies made in a session of this topic.
    public var topicID: Int64?
    public var kind: String?
    /// Leaves out this kind, for example parked-secret placeholders.
    public var excludedKind: String?
    /// Only entries in this pasteboard.
    public var pasteboardID: Int64?
    /// Only entries in which this entity (kind and value) was recognised.
    public var entity: EntityFilter?
    /// Only pinned entries, or only unpinned ones.
    public var isPinned: Bool?
    /// Only starred entries, or only unstarred ones.
    public var isStarred: Bool?
    /// Lists pinned entries before all others, each group in the usual order.
    public var pinnedFirst: Bool
    public var limit: Int
    public var listingOrder: ListingOrder

    public init(
        appBundleID: String? = nil, copiedAfter: Date? = nil, copiedBefore: Date? = nil,
        sessionID: Int64? = nil, topicID: Int64? = nil, kind: String? = nil,
        excludedKind: String? = nil, pasteboardID: Int64? = nil, entity: EntityFilter? = nil,
        isPinned: Bool? = nil, isStarred: Bool? = nil, pinnedFirst: Bool = false, limit: Int = 50,
        listingOrder: ListingOrder = .recent
    ) {
        self.appBundleID = appBundleID
        self.copiedAfter = copiedAfter
        self.copiedBefore = copiedBefore
        self.sessionID = sessionID
        self.topicID = topicID
        self.kind = kind
        self.excludedKind = excludedKind
        self.pasteboardID = pasteboardID
        self.entity = entity
        self.isPinned = isPinned
        self.isStarred = isStarred
        self.pinnedFirst = pinnedFirst
        self.limit = limit
        self.listingOrder = listingOrder
    }
}

public struct SearchHit: Sendable, Equatable {
    public let contentID: Int64
    public let text: String
    public let kind: String
    public let lastCopiedAt: Date
    public let occurrenceCount: Int
    public let lastAppName: String?
    public let lastWindowTitle: String?
    public let lastURL: String?
    public var isPinned = false
    public var isStarred = false
    /// An image whose recognised text is stored and searchable.
    public var hasImageText = false
}
