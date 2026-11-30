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

    @Test func dayAndTimeAreSeparateParts() {
        let parts = AreaDateFormat.dayAndTime(date(30, 11, 2026, 12, 32))
        #expect(parts.day == "30.11.2026")
        #expect(parts.time == "12:32")
    }

    @Test func absoluteJoinsDayAndTime() {
        let moment = date(2, 1, 2027, 9, 5)
        let parts = AreaDateFormat.dayAndTime(moment)
        #expect(AreaDateFormat.absolute(moment) == "\(parts.day), \(parts.time)")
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
