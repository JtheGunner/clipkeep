import ClipKnotCore
import Foundation

/// An entry row of the list. The same text can be copied twice in a session, so the position, not
/// the content, identifies a row.
public struct EntryRow: Identifiable, Equatable, Sendable {
    public let id: Int
    public let row: ClipboardRow
}

/// The days of one month, so a long history stays easy to scan in the day filter.
public struct MonthOfDays: Identifiable, Equatable {
    /// Midnight of the first day of the month.
    public let month: Date
    public let days: [DayChoice]

    public var id: Date { month }

    /// Groups days that follow each other by calendar month, keeping their order.
    public static func group(_ days: [DayChoice], calendar: Calendar = .current) -> [MonthOfDays] {
        var months: [MonthOfDays] = []
        for choice in days {
            let month = calendar.dateInterval(of: .month, for: choice.day)?.start ?? choice.day
            if let last = months.last, last.month == month {
                months[months.count - 1] = MonthOfDays(month: month, days: last.days + [choice])
            } else {
                months.append(MonthOfDays(month: month, days: [choice]))
            }
        }
        return months
    }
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

/// One line of the clipboard table: a day header or an entry. A table has no sections, so the
/// day headers are rows of their own in front of the entries of their day.
struct ClipboardTableItem: Identifiable, Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case day(Date)
        case entry(EntryRow)
    }

    /// An entry keeps the id of its row; a day header gets a negative id no entry has.
    let id: Int
    let content: Content

    var entry: EntryRow? {
        if case .entry(let entry) = content { entry } else { nil }
    }

    /// The lines of the groups in order: each day header followed by its entries.
    static func items(from groups: [EntryGroup]) -> [ClipboardTableItem] {
        groups.enumerated().flatMap { index, group -> [ClipboardTableItem] in
            let header = group.day.map { [ClipboardTableItem(id: -(index + 1), content: .day($0))] }
            return (header ?? [])
                + group.rows.map {
                    ClipboardTableItem(id: $0.id, content: .entry($0))
                }
        }
    }
}
