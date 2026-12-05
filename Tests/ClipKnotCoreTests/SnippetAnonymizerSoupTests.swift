import Foundation
import Testing

@testable import ClipKnotCore

/// Random mixtures of keys, quotes and separators, drawn with a fixed seed.
@Suite struct SnippetAnonymizerSoupTests {
    private static let pieces = [
        "password=", "token: ", "\"secret\": ", "Authorization: Bearer ", "Qx7" + "KpMmZw",
        "ab", " ", "\n", "\"", "'", "\\", ";", ",", "&", "|", "=", " # ", "<VALUE>", "(", ")",
    ]

    @Test func anonymisingTwiceEqualsOnce() {
        let anonymizer = SnippetAnonymizer()
        var failures: [String] = []
        var state: UInt64 = 185
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        for _ in 0..<100_000 {
            let input = (0..<(2 + next(10))).map { _ in Self.pieces[next(Self.pieces.count)] }
                .joined()
            let once = anonymizer.anonymize(input)
            if anonymizer.anonymize(once) != once { failures.append(input) }
        }

        let shortest = failures.sorted { $0.count < $1.count }.prefix(12)
        #expect(
            failures.count == 0,
            "\(shortest.map { [$0, anonymizer.anonymize($0), anonymizer.anonymize(anonymizer.anonymize($0))] })"
        )
    }
}
