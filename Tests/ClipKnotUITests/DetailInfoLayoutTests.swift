import Foundation
import Testing

@testable import ClipKnotCore
@testable import ClipKnotUI

@Suite struct DetailInfoLayoutTests {
    @Test func aNarrowPaneStacksTheSections() {
        #expect(DetailInfoLayout.columnCount(forWidth: 300, sectionCount: 3) == 1)
    }

    @Test func aWidePaneSetsAllSectionsSideBySide() {
        #expect(DetailInfoLayout.columnCount(forWidth: 900, sectionCount: 3) == 3)
    }

    @Test func aMediumPaneFitsTwoColumns() {
        #expect(DetailInfoLayout.columnCount(forWidth: 520, sectionCount: 3, spacing: 12) == 2)
    }

    @Test func neverMoreColumnsThanSections() {
        #expect(DetailInfoLayout.columnCount(forWidth: 2_000, sectionCount: 2) == 2)
    }

    @Test func anUnmeasuredOrEmptyPaneGivesOneColumn() {
        #expect(DetailInfoLayout.columnCount(forWidth: 0, sectionCount: 3) == 1)
        #expect(DetailInfoLayout.columnCount(forWidth: 800, sectionCount: 0) == 1)
    }
}

@MainActor
@Suite struct DetailInfoTests {
    private let copiedAt = Date(timeIntervalSince1970: 1_700_000_000)

    private func detail(
        occurrences: [EntryOccurrence], occurrenceCount: Int? = nil,
        entities: [SessionSummary.EntityShare] = [], score: ScoreExplanation? = nil
    ) -> EntryDetail {
        EntryDetail(
            contentID: 1, text: "text", kind: "text", isPinned: false, isStarred: false,
            occurrenceCount: occurrenceCount ?? occurrences.count, occurrences: occurrences,
            entities: entities, score: score, imageText: nil, imageTextWithheld: false,
            flavourTypes: [])
    }

    private func occurrence(app: String? = nil, window: String? = nil, url: String? = nil)
        -> EntryOccurrence
    {
        EntryOccurrence(
            copiedAt: copiedAt, appName: app, windowTitle: window, url: url, sessionID: nil)
    }

    private var score: ScoreExplanation {
        ScoreExplanation(
            components: [ScoreComponent(name: "kind", value: 0.5, detail: "text")], total: 0.5,
            importance: 0.6, tier: .warm)
    }

    private var time: String { ClipboardFormat().dateTime(copiedAt) }

    @Test func aFullEntryFillsAllThreeSectionsInOrder() {
        let info = DetailInfo(
            entry: detail(
                occurrences: [occurrence(app: "Safari", window: "Doku", url: "https://a.b")],
                entities: [SessionSummary.EntityShare(kind: "url", value: "https://a.b", count: 1)],
                score: score),
            imageSize: nil)
        #expect(info.sections.map(\.section) == [.history, .source, .importance])
        let history = info.sections[0].lines
        #expect(history.prefix(2) == ["1× kopiert", "• \(time)"])
        #expect(history.last?.hasPrefix("Erkannt: ") == true)
        #expect(info.sections[1].lines == ["• Safari · Doku · https://a.b"])
        #expect(info.sections[2].lines.last == "Ablage: \(ClipboardFormat.tierName(.warm))")
    }

    @Test func anEntryWithoutScoreOrPlaceKeepsOnlyTheHistory() {
        let info = DetailInfo(entry: detail(occurrences: [occurrence()]), imageSize: nil)
        #expect(info.sections.map(\.section) == [.history])
        #expect(info.sections[0].lines == ["1× kopiert", "• \(time)"])
    }

    @Test func aScoreWithoutPlaceGivesHistoryAndImportance() {
        let info = DetailInfo(
            entry: detail(occurrences: [occurrence()], score: score), imageSize: nil)
        #expect(info.sections.map(\.section) == [.history, .importance])
    }

    @Test func olderCopiesAreCountedInTheHistory() {
        let info = DetailInfo(
            entry: detail(occurrences: [occurrence(app: "Mail")], occurrenceCount: 5),
            imageSize: nil)
        #expect(info.historyLines == ["• \(time)", "• … und 4 ältere"])
        #expect(info.sourceLines == ["• Mail"])
    }

    @Test func theImageSizeLeadsTheHistory() {
        let info = DetailInfo(
            entry: detail(occurrences: []), imageSize: PixelSize(width: 640, height: 480))
        #expect(info.sections[0].lines.prefix(2) == ["Grösse: 640 × 480 px", "0× kopiert"])
    }

    @Test func theTextBlockKeepsTheOrderAndWording() {
        let entry = detail(
            occurrences: [occurrence(app: "Safari"), occurrence()], occurrenceCount: 3,
            entities: [SessionSummary.EntityShare(kind: "url", value: "https://a.b", count: 1)],
            score: score)
        let lines = ClipboardModel.infoLines(for: entry)
        let expectedScore = ClipboardFormat().scoreLines(score).map { "  \($0)" }
        #expect(
            lines
                == [
                    "3× kopiert", "• \(time) · Safari", "• \(time)", "• … und 1 ältere",
                    "Erkannt: \(ClipboardFormat.entityKindName("url")) https://a.b", "",
                    "Warum so wichtig:",
                ] + expectedScore)
    }
}
