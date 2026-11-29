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
@Suite struct EntryInfoSectionTests {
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

    private func occurrence(app: String? = nil) -> EntryOccurrence {
        EntryOccurrence(
            copiedAt: copiedAt, appName: app, windowTitle: nil, url: nil, sessionID: nil)
    }

    private var score: ScoreExplanation {
        ScoreExplanation(
            components: [ScoreComponent(name: "kind", value: 0.5, detail: "text")], total: 0.5,
            importance: 0.6, tier: .warm)
    }

    @Test func aFullEntryFillsAllSectionsInOrder() {
        let session = EntryInfo.Session(change: "Wechsel", topic: nil)
        let info = EntryInfo(
            entry: detail(
                occurrences: [occurrence(app: "Safari")],
                entities: [SessionSummary.EntityShare(kind: "url", value: "https://a.b", count: 1)],
                score: score),
            session: session)
        #expect(info.sections == [.occurrences, .session, .entities, .score])
    }

    @Test func anEntryWithoutScoreEntitiesOrSessionKeepsOnlyTheOccurrences() {
        let info = EntryInfo(entry: detail(occurrences: [occurrence()]))
        #expect(info.sections == [.occurrences])
    }

    @Test func aScoreWithoutOccurrencesGivesOnlyTheScore() {
        let info = EntryInfo(entry: detail(occurrences: [], score: score))
        #expect(info.sections == [.score])
    }

    @Test func olderCopiesAreCounted() {
        let info = EntryInfo(
            entry: detail(occurrences: [occurrence(app: "Mail")], occurrenceCount: 5))
        #expect(info.olderOccurrences == 4)
        #expect(info.occurrences.first?.app == "Mail")
    }

    @Test func aTopicWithoutSessionChangeStillGivesTheSessionSection() {
        let topic = EntryInfo.topic(label: "Swift", reason: "von Hand", isManual: true)
        let info = EntryInfo(
            entry: detail(occurrences: []),
            session: EntryInfo.Session(change: nil, topic: topic))
        #expect(info.hasSessionSection)
        #expect(info.topic == topic)
        #expect(info.sections == [.session])
    }
}
