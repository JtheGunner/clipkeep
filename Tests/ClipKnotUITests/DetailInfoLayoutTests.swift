import AppKit
import Foundation
import SwiftUI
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

    /// A scroll view measures its content with an unbounded width. The layout must not trap on it.
    @Test func anUnboundedOrInvalidWidthGivesOneColumn() {
        for width in [CGFloat.infinity, -.infinity, .nan] {
            #expect(DetailInfoLayout.columnCount(forWidth: width, sectionCount: 3) == 1)
        }
    }

    @Test func aProposedWidthIsUsedOnlyWhenItIsUsable() {
        #expect(DetailInfoLayout.usableWidth(proposed: 640) == 640)
        // Zero is a real proposal: the parent asks for the narrowest size.
        #expect(DetailInfoLayout.usableWidth(proposed: 0) == 0)
        for proposed in [nil, CGFloat.infinity, -.infinity, .nan, -10] {
            let narrowest = DetailInfoLayout.minimumColumnWidth
            #expect(DetailInfoLayout.usableWidth(proposed: proposed) == narrowest)
        }
    }
}

/// The crash came from the real layout pass, so this measures the sections the way the detail
/// pane's scroll view does: with an unbounded width.
@MainActor
@Suite struct SectionColumnsMeasuringTests {
    private func measuredSize(of root: some View) -> CGSize {
        NSHostingView(rootView: root).fittingSize
    }

    @Test func sectionsInAScrollViewAreMeasuredWithoutTrapping() {
        let root = ScrollView {
            SectionColumns {
                Text("Vorkommen")
                Text("Sitzung")
                Text("Entitäten")
            }
        }
        let size = measuredSize(of: root)
        #expect(size.width.isFinite)
        #expect(size.height.isFinite)
    }

    @Test func sectionsMeasuredWithAnInfiniteProposalGiveAFiniteSize() {
        let hosting = NSHostingController(
            rootView: SectionColumns {
                Text("Vorkommen")
                Text("Sitzung")
            })
        let unbounded = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
        let size = hosting.sizeThatFits(in: unbounded)
        #expect(size.width.isFinite)
        #expect(size.height.isFinite)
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
