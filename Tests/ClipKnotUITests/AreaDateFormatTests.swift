import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite("Area date format")
struct AreaDateFormatTests {
    private func date(_ day: Int, _ month: Int, _ year: Int, _ hour: Int, _ minute: Int) -> Date {
        let parts = DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute)
        return Calendar.current.date(from: parts)!
    }

    /// The date as macOS writes it for the region and clock settings in force.
    private func system(
        dateStyle: DateFormatter.Style, timeStyle: DateFormatter.Style, _ date: Date
    )
        -> String
    {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.dateStyle = dateStyle
        formatter.timeStyle = timeStyle
        return formatter.string(from: date)
    }

    @Test func dayAndTimeAreSeparateParts() {
        let moment = date(30, 11, 2026, 12, 32)
        let parts = AreaDateFormat.dayAndTime(moment)
        #expect(parts.day == system(dateStyle: .medium, timeStyle: .none, moment))
        #expect(parts.time == system(dateStyle: .none, timeStyle: .short, moment))
    }

    @Test func absoluteJoinsDayAndTime() {
        let moment = date(2, 1, 2027, 9, 5)
        let parts = AreaDateFormat.dayAndTime(moment)
        #expect(AreaDateFormat.absolute(moment) == "\(parts.day) \(parts.time)")
        #expect(!AreaDateFormat.absolute(moment).contains(","))
    }

    @Test func relativeCountsFromTheGivenNow() {
        let now = date(30, 11, 2026, 12, 0)
        let earlier = now.addingTimeInterval(-3 * 3600)
        #expect(AreaDateFormat.relative(earlier, now: now) == "vor 3 Std.")
    }

    @Test func relativeFutureDatesStayReadable() {
        let now = date(30, 11, 2026, 12, 0)
        #expect(AreaDateFormat.relative(now.addingTimeInterval(3600), now: now) == "in 1 Std.")
    }
}
