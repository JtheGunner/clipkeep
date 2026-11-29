import Testing

@testable import ClipKnotUI

@Suite struct NavigationHistoryTests {
    private static let all = AppArea.allCases

    private static func history(_ areas: [AppArea]) -> NavigationHistory {
        var history = NavigationHistory(startingAt: areas[0])
        for area in areas.dropFirst() { history.record(area) }
        return history
    }

    @Test func aSingleEntryHasNoTarget() {
        let history = NavigationHistory(startingAt: .clipboard)
        #expect(history.backTarget(available: Self.all) == nil)
        #expect(history.forwardTarget(available: Self.all) == nil)
        #expect(!history.canGoBack(available: Self.all))
        #expect(!history.canGoForward(available: Self.all))
    }

    @Test func recordingTheCurrentAreaIsIgnored() {
        var history = Self.history([.clipboard, .notes])
        history.record(.notes)
        #expect(history.entries == [.clipboard, .notes])
    }

    @Test func backAndForwardRoundTrip() {
        var history = Self.history([.clipboard, .notes, .settings])
        #expect(history.moveBack(available: Self.all) == .notes)
        #expect(history.moveBack(available: Self.all) == .clipboard)
        #expect(history.moveBack(available: Self.all) == nil)
        #expect(history.moveForward(available: Self.all) == .notes)
        #expect(history.moveForward(available: Self.all) == .settings)
        #expect(history.moveForward(available: Self.all) == nil)
        #expect(history.current == .settings)
    }

    @Test func aNewVisitClearsTheForwardPart() {
        var history = Self.history([.clipboard, .notes, .settings])
        history.moveBack(available: Self.all)
        history.moveBack(available: Self.all)
        history.record(.templates)
        #expect(history.entries == [.clipboard, .templates])
        #expect(!history.canGoForward(available: Self.all))
    }

    @Test func theCapDropsTheOldestAndKeepsTheIndexOnTheNewest() {
        var history = NavigationHistory(startingAt: .clipboard)
        for step in 1...120 { history.record(step.isMultiple(of: 2) ? .clipboard : .notes) }
        #expect(history.entries.count == NavigationHistory.capacity)
        #expect(history.index == NavigationHistory.capacity - 1)
        #expect(history.current == .clipboard)
        var steps = 0
        while history.moveBack(available: Self.all) != nil { steps += 1 }
        #expect(steps == NavigationHistory.capacity - 1)
    }

    @Test func unavailableEntriesAreSkipped() {
        var history = Self.history([.clipboard, .notes, .settings])
        let available: [AppArea] = [.clipboard, .settings]
        #expect(history.backTarget(available: available) == .clipboard)
        #expect(history.moveBack(available: available) == .clipboard)
        #expect(history.forwardTarget(available: available) == .settings)
    }

    @Test func entriesEqualToTheCurrentAreaNeverCauseANoOpStep() {
        var history = Self.history([.clipboard, .notes, .clipboard, .settings])
        let available: [AppArea] = [.clipboard, .settings]
        #expect(history.moveBack(available: available) == .clipboard)
        #expect(history.moveBack(available: available) == nil)
        #expect(history.current == .clipboard)
    }

    @Test func noAvailableEntryMeansNoTarget() {
        let history = Self.history([.clipboard, .notes, .settings])
        #expect(history.backTarget(available: []) == nil)
        #expect(!history.canGoBack(available: []))
        #expect(!history.canGoForward(available: []))
    }

    @Test func aSkippedEntryIsReachableAgainOnceAvailable() {
        var history = Self.history([.notes, .clipboard])
        #expect(history.backTarget(available: [.clipboard, .settings]) == nil)
        #expect(history.moveBack(available: Self.all) == .notes)
    }
}
