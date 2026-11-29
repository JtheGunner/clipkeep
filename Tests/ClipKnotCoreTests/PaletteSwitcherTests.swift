import Testing

@testable import ClipKnotCore

@Suite struct PaletteSwitcherTests {
    private let order = ["clipboard", "snippets", "templates", "queue"]

    private func switcher(
        active: String, without hidden: Set<String> = []
    ) -> PaletteSwitcher<String> {
        PaletteSwitcher(order: order, active: active, isAvailable: { !hidden.contains($0) })
    }

    @Test func listsOnlyAvailableModesInTabOrder() {
        let result = switcher(active: "clipboard", without: ["snippets"])
        #expect(result.segments == ["clipboard", "templates", "queue"])
    }

    @Test func selectsTheActiveMode() {
        #expect(switcher(active: "templates").selectedIndex == 2)
    }

    @Test func unavailableActiveModeSelectsNothing() {
        #expect(switcher(active: "snippets", without: ["snippets"]).selectedIndex == -1)
    }

    @Test func clickMapsToTheSegmentMode() {
        let result = switcher(active: "clipboard", without: ["snippets"])
        #expect(result.target(forClickedSegment: 1) == "templates")
    }

    @Test func outOfRangeClickIsIgnored() {
        let result = switcher(active: "clipboard")
        #expect(result.target(forClickedSegment: -1) == nil)
        #expect(result.target(forClickedSegment: 4) == nil)
    }

    @Test func clickingTheActiveModeIsANoOp() {
        #expect(switcher(active: "queue").target(forClickedSegment: 3) == nil)
    }
}
