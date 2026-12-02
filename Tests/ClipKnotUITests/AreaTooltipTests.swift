import ClipKnotCore
import Foundation
import SwiftUI
import Testing

@testable import ClipKnotUI

@Suite("Area tooltip")
struct AreaTooltipTests {
    private func lines(_ count: Int) -> String {
        (1...count).map { "line \($0)" }.joined(separator: "\n")
    }

    @Test func aShortTextIsKeptAsItIs() {
        let text = "SELECT *\n    FROM entries\r\n\n\tWHERE id = 1"
        #expect(AreaTooltip.limited(text) == text)
    }

    @Test func theLimitsAreTwentyLinesAndAThousandCharacters() {
        #expect(AreaTooltip.maximumLines == 20)
        #expect(AreaTooltip.maximumCharacters == 1_000)
    }

    @Test func linesBeyondTheLimitAreCutAndMarked() {
        #expect(AreaTooltip.limited(lines(25)) == lines(20) + "…")
    }

    @Test func exactlyTheMaximumOfLinesIsNotMarked() {
        #expect(AreaTooltip.limited(lines(20)) == lines(20))
        #expect(AreaTooltip.limited(lines(20) + "\n") == lines(20))
    }

    @Test func charactersBeyondTheLimitAreCutAndMarked() {
        let exact = String(repeating: "a", count: 1_000)
        #expect(AreaTooltip.limited(exact) == exact)
        #expect(AreaTooltip.limited(exact + "b") == exact + "…")
    }

    @Test func theEarlierOfBothLimitsWins() {
        let long = Array(repeating: String(repeating: "a", count: 99), count: 30)
            .joined(separator: "\n")
        #expect(AreaTooltip.limited(long) == String(long.prefix(1_000)) + "…")
    }

    @Test func theFirstColumnShowsTheFullTextRatherThanTheTitle() {
        #expect(
            AreaTooltip.primary(title: "eins", fullText: "eins\n  zwei", subline: nil)
                == "eins\n  zwei")
    }

    @Test func withoutAFullTextTheFirstColumnShowsTheTitle() {
        #expect(AreaTooltip.primary(title: "Name", fullText: nil, subline: nil) == "Name")
        #expect(
            AreaTooltip.primary(title: "Leere Notiz", fullText: " \n", subline: nil)
                == "Leere Notiz")
    }

    @Test func aSublineFollowsTheTextAndSurvivesTheCut() {
        #expect(
            AreaTooltip.primary(title: "a", fullText: lines(25), subline: "git")
                == lines(20) + "…\n\ngit")
        #expect(AreaTooltip.primary(title: "a", fullText: "a", subline: "  ") == "a")
    }
}

@MainActor
@Suite("Area primary layout tooltip")
struct AreaPrimaryLayoutTooltipTests {
    private func tooltip(subtitle: String, fullText: String, includesSubtitle: Bool) -> String {
        AreaPrimaryLayout(
            hasLeading: false, title: "Titel", subtitle: subtitle, fullText: fullText,
            tooltipIncludesSubtitle: includesSubtitle
        ) { EmptyView() }.tooltip
    }

    @Test func aSublineIsOnlyAddedWhenAskedFor() {
        #expect(tooltip(subtitle: "3 Zeichen", fullText: "abc", includesSubtitle: false) == "abc")
        #expect(
            tooltip(subtitle: "git", fullText: "git push origin", includesSubtitle: true)
                == "git push origin\n\ngit")
    }
}

private final class TooltipVault: SecretVault, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: String] = [:]

    func store(_ secret: String, key: String) throws { lock.withLock { items[key] = secret } }
    func read(key: String) throws -> String? { lock.withLock { items[key] } }
    func delete(key: String) throws { lock.withLock { _ = items.removeValue(forKey: key) } }
    func keys() throws -> [String] { lock.withLock { Array(items.keys) } }
}

@MainActor
@Suite("Clipboard row tooltip")
struct ClipboardRowTooltipTests {
    private let directory: URL
    private let database: Database

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardRowTooltipTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        database = try Database(
            path: directory.appendingPathComponent("db").path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
    }

    private func openedModel() -> ClipboardModel {
        let model = ClipboardModel(
            database: database,
            services: ClipboardServices(notes: NoteStore(database: database)),
            thumbnails: ThumbnailCache())
        model.open()
        return model
    }

    /// The size and marks under the title are wider than the narrowest content column.
    @Test func theSizeAndMarksFollowTheText() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try ContentStore(database: database).record(text: "eins\n  zwei")
        let model = openedModel()
        model.selectRow(try #require(model.rows.first?.id))
        model.togglePinned()
        model.toggleStarred()

        let entry = try #require(model.rows.first)
        #expect(
            ClipboardContentCell(model: model, entry: entry).layout.tooltip
                == "eins\n  zwei\n\n11 Zeichen · angeheftet · markiert")
    }

    @Test func aSecretEntryShowsOnlyItsPlaceholderLabel() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let secret = "sk-ant-api03-" + String(repeating: "aB3dE6gH9k", count: 8)
        let parker = SecretParker(
            database: database, store: ContentStore(database: database), vault: TooltipVault())
        #expect(parker.park(secret: secret, context: CopyContext(), copiedAt: Date()))
        let model = openedModel()

        let entry = try #require(model.rows.first)
        #expect(entry.row.isSecret)
        let tooltip = ClipboardContentCell(model: model, entry: entry).layout.tooltip
        let label = try #require(try parker.pending().first?.label)
        #expect(tooltip == "\(label)\n\n\(label.count) Zeichen · Secret")
        #expect(!tooltip.contains("aB3dE6gH9k"))
    }
}
