import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct SettingsRemainderCleanupTests {
    private static let leftOver = "DB_PASSWORD=\"<VALUE> correct horse\" ./run.sh"

    @MainActor private struct Fixture {
        let directory: URL
        let snippets: SnippetStore
        let model: SettingsModel

        init(texts: [String]) throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("SettingsRemainderCleanupTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            let database = try Database(
                path: directory.appendingPathComponent("db").path,
                key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            snippets = SnippetStore(database: database)
            for text in texts {
                _ = try snippets.add(text: text, language: .shell, origin: .auto, appName: nil)
            }
            model = SettingsModel(
                services: SettingsServices(
                    snippets: snippets,
                    defaults: UserDefaults(
                        suiteName: "SettingsRemainderCleanupTests-\(UUID().uuidString)")!))
        }

        func texts() throws -> [String] {
            try snippets.list(limit: 10).map(\.text)
        }

        func check() async {
            model.startRemainderCheck()
            await model.remainderTask?.value
        }

        func remove() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    @Test func theCheckAsksAndChangesNothing() async throws {
        let fixture = try Fixture(texts: [Self.leftOver, "ls -la /tmp"])
        defer { fixture.remove() }

        await fixture.check()

        #expect(fixture.model.remainderPrompt == 1)
        #expect(try fixture.texts().contains(Self.leftOver))
    }

    @Test func cancellingLeavesEverythingAsItWas() async throws {
        let fixture = try Fixture(texts: [Self.leftOver])
        defer { fixture.remove() }
        await fixture.check()

        fixture.model.cancelRemainderCleanup()
        fixture.model.confirmRemainderCleanup()
        await fixture.model.remainderTask?.value

        #expect(fixture.model.remainderPrompt == nil)
        #expect(try fixture.texts() == [Self.leftOver])
    }

    @Test func confirmingCleansAndReports() async throws {
        let fixture = try Fixture(texts: [Self.leftOver])
        defer { fixture.remove() }
        await fixture.check()

        fixture.model.confirmRemainderCleanup()
        await fixture.model.remainderTask?.value

        #expect(try fixture.texts() == ["DB_PASSWORD=\"<VALUE>\" ./run.sh"])
        #expect(fixture.model.remainderCleanup == .finished("Bereinigte Snippets: 1."))
    }

    @Test func nothingToCleanIsReportedWithoutAsking() async throws {
        let fixture = try Fixture(texts: ["ls -la /tmp"])
        defer { fixture.remove() }

        await fixture.check()

        #expect(fixture.model.remainderPrompt == nil)
        #expect(fixture.model.remainderCleanup == .finished("Keine Reste gefunden."))
    }

    @Test func theCheckNeedsAStore() {
        let model = SettingsModel(services: SettingsServices())

        model.startRemainderCheck()

        #expect(!model.canCleanRemainders)
        #expect(model.remainderCleanup == .idle)
    }

    @Test func textsThatNeedReviewAreNamed() {
        let report = SnippetRemainderReport(cleaned: 2, needingReview: 1)

        #expect(
            SettingsModel.describe(report)
                == "Bereinigte Snippets: 2. Von Hand zu prüfen: 1 (bereinigt gäbe es den Text doppelt)."
        )
    }
}
