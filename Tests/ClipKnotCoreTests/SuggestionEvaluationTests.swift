import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct SuggestionEvaluationTests {
    private static let evalDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("eval")

    private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try JSONDecoder().decode(
            type, from: Data(contentsOf: Self.evalDirectory.appendingPathComponent(name)))
    }

    private func metrics(hit: Double = 0.8) -> SuggestionMetrics {
        SuggestionMetrics(
            pasteCount: 100, coverage: 0.9, hitAt1: hit - 0.2, hitAtLimit: hit,
            limit: 3, meanReciprocalRank: 0.7, precision: 0.3, recentCopiesHitAtLimit: 0.5)
    }

    /// The regression guard: quality may not fall below the stored baseline, and the heuristic
    /// has to beat a palette that only lists the latest copies.
    @Test func theSyntheticPastesStayAtOrAboveTheBaseline() throws {
        let corpus = try load(PasteEvalCorpus.self, "synthetic-pastes.json")
        let baseline = try load(SuggestionBaseline.self, "suggestion-baseline.json")

        let result = try SuggestionEvaluator.run(corpus: corpus)

        let regressions = baseline.regressions(of: result)
        #expect(regressions.isEmpty, "\(regressions)")
        #expect(result.hitAtLimit > result.recentCopiesHitAtLimit + 0.1)
    }

    @Test func theCommittedPasteDataHoldsNoSecretsOrPersonalData() throws {
        let corpus = try load(PasteEvalCorpus.self, "synthetic-pastes.json")
        let detector = SecretDetector()
        for event in corpus.events {
            #expect(!detector.containsSecret(in: event.text), "\(event.text) looks like a secret")
            #expect(!event.text.contains("@"), "\(event.text) contains an address")
        }
        let urls = corpus.events.flatMap { $0.text.split(separator: " ") }
            .filter { $0.hasPrefix("http") }
        #expect(urls.allSatisfy { $0.contains(".example.org/") })
    }

    @Test func aHabitIsLearnedAndPredicted() throws {
        var events: [PasteEvalEvent] = []
        for (index, text) in ["alpha step", "beta step", "gamma step"].enumerated() {
            events.append(PasteEvalEvent(kind: .copy, text: text, minute: Double(index), app: "n"))
        }
        // Six days of the same routine: the second and third paste are predictable.
        for day in 1...6 {
            for (index, text) in ["alpha step", "beta step", "gamma step"].enumerated() {
                events.append(
                    PasteEvalEvent(
                        kind: .paste, text: text, minute: Double(day * 1_440 + index),
                        app: "terminal"))
            }
        }

        let result = try SuggestionEvaluator.run(corpus: PasteEvalCorpus(events: events))

        #expect(result.pasteCount == 18)
        #expect(result.hitAtLimit > 0.7)
    }

    @Test func withoutPastesThereIsNothingToJudge() throws {
        let corpus = PasteEvalCorpus(events: [
            PasteEvalEvent(kind: .copy, text: "only a copy", minute: 0, app: nil)
        ])
        #expect(throws: SuggestionEvalError.noPastes) {
            try SuggestionEvaluator.run(corpus: corpus)
        }
    }

    @Test func aRealClipboardIsJudgedInPlaceWithoutWritingToIt() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let origin = Date(timeIntervalSince1970: 1_800_000_000)
        let id = try store.record(text: "kept text", copiedAt: origin).contentID
        for day in 1...3 {
            try database.write {
                try $0.execute(
                    "INSERT INTO paste_events (content_id, pasted_at, app_bundle_id) VALUES (?, ?, 'a')",
                    [.int(id), SQLValue(origin.addingTimeInterval(Double(day) * 86_400))])
            }
        }
        let readOnly = try Database(path: temp.path, key: temp.key, readOnly: true)

        let result = try SuggestionEvaluator.run(database: readOnly)

        #expect(result.pasteCount == 3)
        #expect(result.hitAtLimit == 2.0 / 3.0)
    }

    // MARK: - Baseline and report

    @Test func aDropInQualityIsARegression() {
        let baseline = SuggestionBaseline(metrics: metrics(hit: 0.8))
        #expect(baseline.regressions(of: metrics(hit: 0.8)).isEmpty)
        #expect(baseline.regressions(of: metrics(hit: 0.79)).isEmpty)
        #expect(
            baseline.regressions(of: metrics(hit: 0.5)).map(\.metric).contains("hit@3"))
        var fewer = metrics(hit: 0.8)
        fewer.pasteCount = 10
        #expect(baseline.regressions(of: fewer).map(\.metric) == ["pastes"])
    }

    @Test func theReportHoldsNumbersAndTheRegressions() {
        let text = metrics().report(
            title: "Test",
            regressions: [SuggestionRegression(metric: "hit@3", baseline: 0.8, actual: 0.5)])
        #expect(text.contains("| Hit@3 | 80.0 % |"))
        #expect(text.contains("| Pastes judged | 100 |"))
        #expect(text.contains("- hit@3: 0.500 (baseline 0.800)"))
        #expect(metrics().report(title: "T").contains("No regression"))
    }
}
