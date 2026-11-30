import Foundation

/// How every table and list of the areas writes a date. One place, so a date reads the same in
/// each area; the formats are German, like the rest of the window.
///
/// - `relative`: "vor 9 Sek.", for how recently something happened. Used where the exact moment
///   does not matter.
/// - `absolute`: day and time in one line, for a detail line or a column wide enough for it.
/// - `dayAndTime`: the day and the time as two parts. A table column shows the day on the first
///   line and the time below it in the secondary style (`AreaDateCell`), so the two do not run
///   into one string that is cut in the middle when the column is narrow.
@MainActor
enum AreaDateFormat {
    private static let relativeDates: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.unitsStyle = .short
        return formatter
    }()

    private static let days: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private static let times: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    private static let absoluteDates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static func relative(_ date: Date, now: Date = Date()) -> String {
        relativeDates.localizedString(for: date, relativeTo: now)
    }

    static func absolute(_ date: Date) -> String { absoluteDates.string(from: date) }

    static func dayAndTime(_ date: Date) -> (day: String, time: String) {
        (days.string(from: date), times.string(from: date))
    }
}
