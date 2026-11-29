import ClipKnotCore
import Foundation

/// An entry row of the list. The same text can be copied twice in a session, so the position, not
/// the content, identifies a row.
public struct EntryRow: Identifiable, Equatable {
    public let id: Int
    public let row: ClipboardRow
}

/// A day the day filter offers, with the number of sessions that started on it.
public struct DayChoice: Equatable, Sendable {
    public let day: Date
    public let sessionCount: Int
}

/// Entries that share a header in the list: one day, or all rows without a header.
public struct EntryGroup: Identifiable, Equatable {
    /// The day the group stands for; nil for the one group of a list that is not grouped.
    public let day: Date?
    public let rows: [EntryRow]

    /// The position of the first row, which no other group shares.
    public var id: Int { rows.first?.id ?? -1 }

    /// Groups rows that follow each other and were copied on the same day. A day that appears
    /// again later starts a new group, so the order of the rows never changes.
    public static func byDay(_ rows: [EntryRow], calendar: Calendar = .current) -> [EntryGroup] {
        var groups: [EntryGroup] = []
        var currentDay: Date?
        var currentRows: [EntryRow] = []
        for entry in rows {
            let day = calendar.startOfDay(for: entry.row.copiedAt)
            if day != currentDay, let finished = currentDay {
                groups.append(EntryGroup(day: finished, rows: currentRows))
                currentRows = []
            }
            currentDay = day
            currentRows.append(entry)
        }
        if let currentDay { groups.append(EntryGroup(day: currentDay, rows: currentRows)) }
        return groups
    }

    /// All rows in one group without a header, for a list whose order is not by date.
    public static func ungrouped(_ rows: [EntryRow]) -> [EntryGroup] {
        rows.isEmpty ? [] : [EntryGroup(day: nil, rows: rows)]
    }
}
