import ClipKnotCore
import Foundation

/// What the sidebar of the clipboard history area can select. It decides what the entry list shows and
/// what the search looks in.
public enum SidebarItem: Hashable, Sendable {
    case all
    case day(Date)
    case topic(Int64)
    case session(Int64)

    var scope: ClipboardScope {
        switch self {
        case .all: .all
        case .day(let date): .day(date)
        case .topic(let id): .topic(id)
        case .session(let id): .session(id)
        }
    }
}

/// One line of the sidebar, in the order it is shown.
public enum SidebarRow: Equatable, Identifiable {
    case all
    case day(DaySection, isExpanded: Bool)
    case topic(TopicSummary, isExpanded: Bool)
    case session(SessionSummary)

    public var id: SidebarItem {
        switch self {
        case .all: .all
        case .day(let section, _): .day(section.day)
        case .topic(let topic, _): .topic(topic.id)
        case .session(let session): .session(session.id)
        }
    }
}

/// An entry row of the list. The same text can be copied twice in a session, so the position, not
/// the content, identifies a row.
public struct EntryRow: Identifiable, Equatable {
    public let id: Int
    public let row: ClipboardRow
}

/// A sidebar mode: sessions grouped by day, or by topic.
public enum ClipboardMode: Int, Sendable, CaseIterable {
    case days
    case topics
}
