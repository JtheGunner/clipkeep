import Foundation
import Testing

@testable import ClipKnotCore

/// Fake values are assembled at runtime so no secret-shaped literal sits in the repository. Each
/// head is detected on its own; the tails stand for the rest of a value.
private enum Fake {
    static let head = "Qx7" + "KpMmZw"
    static let tail = "Vb9" + "NrTtLs"
    static let secondHead = "Hj4" + "DfGgYc"
    static let secondTail = "Wm2" + "SaEeUo"
    static let all = [head, tail, secondHead, secondTail]
}

private struct Case: Sendable, CustomTestStringConvertible {
    let input: String
    let expected: String

    init(_ input: String, _ expected: String) {
        self.input = input
        self.expected = expected
    }

    var testDescription: String { input }
}

private let first = "token=\(Fake.head)"
private let phrase = "\(Fake.secondHead) correct \(Fake.secondTail)"

/// A key that stands inside the value of an earlier key, and quotes shared between keys.
private let overlapping: [Case] = [
    Case("\(first),password=\"\(phrase)\"", "token=<VALUE>"),
    Case("\(first)&password=\"\(phrase)\"", "token=<VALUE>"),
    Case("\(first);secret=\"\(phrase)\" run", "token=<VALUE> run"),
    Case("\(first),password='\(phrase)',user=x", "token=<VALUE>"),
    Case("\(first),password=\"a b \(Fake.secondTail)\" run", "token=<VALUE> run"),
    Case(
        "helm --set \(first),db.password=\"\(phrase)\",a.secret=\"\(phrase)\" chart",
        "helm --set token=<VALUE> chart"),
    Case(
        "\(first),password=\(Fake.secondHead),secret=\"\(phrase)\"", "token=<VALUE>"),
    Case(
        "A_PASSWORD=\"\(Fake.head)!\" API_TOKEN=\(Fake.secondHead)\",\(Fake.secondTail)",
        "A_PASSWORD=\"<VALUE>\" API_TOKEN=<VALUE>"),
    Case(
        "DB_PASSWORD=\"\(Fake.head)!\"; grep \"password=\" /etc/app/config.ini",
        "DB_PASSWORD=\"<VALUE>\"; grep \"password=\" /etc/app/config.ini"),
    Case(
        "A_PASSWORD='\(Fake.head)!' B_TOKEN='\(Fake.secondHead)!'; grep 'password=' app.ini",
        "A_PASSWORD='<VALUE>' B_TOKEN='<VALUE>'; grep 'password=' app.ini"),
    // An unbalanced quote pairs with the next key's opening quote.
    Case(
        "A_PASSWORD=\"\(Fake.head)\nexport B_TOKEN=\"\(phrase)\"", "A_PASSWORD=\"<VALUE>\""),
]

/// What the previous version stored for such inputs.
private let storedOverlaps: [Case] = [
    Case("token=<VALUE>,password=\"<VALUE> correct \(Fake.tail)\"", "token=<VALUE>"),
    Case("token=<VALUE>;secret='<VALUE> \(Fake.tail)' run", "token=<VALUE> run"),
]

private enum Matrix {
    static let keys = ["password=", "DB_TOKEN=", "api_key: ", "\"secret\": ", "--password="]
    static let separators = [" ", ",", ";", "&", "; ", ", ", " && ", "\n", "|"]
    static let unterminated = "\"<head> <tail>"

    /// `<head>` and `<tail>` stand for the two parts of a value.
    static let values = [
        "<head>", "<head>!", "<head>;<tail>", "<head>,<tail>", "<head>\"<tail>",
        "\"<head>\"", "\"<head>!\"", "\"<head> <tail>\"", "\"<head>;<tail>\"",
        "\"<head>, <tail>!\"", "'<head>!'", "'<head> <tail>'", "'<head>\" <tail>'",
        unterminated,
    ]

    static func value(_ shape: String, head: String, tail: String) -> String {
        shape.replacingOccurrences(of: "<head>", with: head)
            .replacingOccurrences(of: "<tail>", with: tail)
    }

    /// An unbalanced quote is only meaningful in the value written without a closing one.
    static let paired = values.filter { $0 != "<head>\"<tail>" && $0 != unterminated }
}

@Suite struct SnippetAnonymizerOverlapTests {
    private let anonymizer = SnippetAnonymizer()

    @Test(arguments: overlapping + storedOverlaps)
    fileprivate func redactsOverlappingAssignments(sample: Case) {
        let once = anonymizer.anonymize(sample.input)

        #expect(once == sample.expected)
        #expect(anonymizer.anonymize(once) == once)
    }

    @Test(arguments: storedOverlaps)
    fileprivate func cleansStoredOverlappingRemainders(sample: Case) {
        #expect(anonymizer.removingRemainders(from: sample.input) == sample.expected)
    }

    @Test func noFragmentSurvivesAnyCombinationOfTwoAssignments() {
        var failures: [String] = []
        for firstKey in Matrix.keys {
            for firstShape in Matrix.values {
                let one =
                    firstKey + Matrix.value(firstShape, head: Fake.head, tail: Fake.tail)
                for secondKey in Matrix.keys {
                    for secondShape in Matrix.values {
                        let two =
                            secondKey
                            + Matrix.value(
                                secondShape, head: Fake.secondHead, tail: Fake.secondTail)
                        for separator in Matrix.separators {
                            check("run " + one + separator + two, into: &failures)
                        }
                    }
                }
            }
        }

        #expect(failures.count == 0, "\(failures.prefix(5))")
    }

    /// Three assignments, with keys at the start of a line, schemes and several lines. The
    /// combinations are drawn with a fixed seed, so a failure repeats.
    @Test func noFragmentSurvivesSampledCombinationsOfThreeAssignments() {
        var failures: [String] = []
        var state: UInt64 = 20_261_205
        func pick(_ choices: [String]) -> String {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return choices[Int((state >> 33) % UInt64(choices.count))]
        }
        let prefixes = ["run ", "", "  - ", "x ", "# don't\n", "curl -H "]
        let keys = Matrix.keys + ["Authorization: Bearer ", "password = ", "secret:\n  "]
        let separators = Matrix.separators + ["\n  ", " # ", "="]
        let parts = [
            (Fake.head, Fake.tail), (Fake.secondHead, Fake.secondTail),
            (Fake.head, Fake.secondTail),
        ]
        for _ in 0..<30_000 {
            var input = pick(prefixes)
            for (index, part) in parts.enumerated() {
                if index > 0 { input += pick(separators) }
                // An unbalanced quote is only given to the first value.
                let shape = pick(index == 0 ? Matrix.values : Matrix.paired)
                input += pick(keys) + Matrix.value(shape, head: part.0, tail: part.1)
            }
            check(input, into: &failures)
        }

        #expect(failures.count == 0, "\(failures.prefix(8))")
    }

    @Test func noFragmentSurvivesInsideAnOuterString() {
        var failures: [String] = []
        let wraps: [(quote: String, shapes: [String])] = [
            ("\"", ["<head>", "<head>;<tail>", "'<head>!'", "'<head> <tail>'"]),
            ("'", ["<head>", "<head>;<tail>", "\"<head>!\"", "\"<head> <tail>\""]),
        ]
        for wrap in wraps {
            for firstShape in wrap.shapes {
                for secondShape in wrap.shapes {
                    for separator in Matrix.separators where separator != "\n" {
                        let one = Matrix.value(firstShape, head: Fake.head, tail: Fake.tail)
                        let two = Matrix.value(
                            secondShape, head: Fake.secondHead, tail: Fake.secondTail)
                        check(
                            "curl -d \(wrap.quote)password=\(one)\(separator)token=\(two)"
                                + "\(wrap.quote) url",
                            into: &failures)
                    }
                }
            }
        }

        #expect(failures.count == 0, "\(failures.prefix(5))")
    }

    @Test func codeBehindTwoValuesStaysAsItIs() {
        let following = " ; grep \"password=\" /etc/app/config.ini"
        var failures: [String] = []
        for firstShape in Matrix.paired {
            for secondShape in Matrix.paired {
                for separator in Matrix.separators {
                    let input =
                        "run password="
                        + Matrix.value(firstShape, head: Fake.head, tail: Fake.tail) + separator
                        + "token="
                        + Matrix.value(
                            secondShape, head: Fake.secondHead, tail: Fake.secondTail) + following
                    if !anonymizer.anonymize(input).hasSuffix(following) { failures.append(input) }
                }
            }
        }

        #expect(failures.count == 0, "\(failures.prefix(5))")
    }

    /// What the previous version stored is the detector's matches replaced and nothing else.
    @Test func cleaningStoredDetectorOutputLeavesNoFragment() {
        var failures: [String] = []
        for firstShape in Matrix.paired {
            for secondShape in Matrix.paired {
                for separator in Matrix.separators {
                    let input =
                        "run password="
                        + Matrix.value(firstShape, head: Fake.head, tail: Fake.tail) + separator
                        + "token="
                        + Matrix.value(
                            secondShape, head: Fake.secondHead, tail: Fake.secondTail)
                    var stored = input
                    for match in SecretDetector().detect(in: input).reversed() {
                        stored.replaceSubrange(match.range, with: "<VALUE>")
                    }
                    let cleaned = anonymizer.removingRemainders(from: stored)
                    if Fake.all.contains(where: cleaned.contains)
                        || anonymizer.removingRemainders(from: cleaned) != cleaned
                    {
                        failures.append("\(stored) -> \(cleaned)")
                    }
                }
            }
        }

        #expect(failures.count == 0, "\(failures.prefix(5))")
    }

    @Test(arguments: [
        String(repeating: "password=\(Fake.head),", count: 6_000),
        String(repeating: "password=\"\(Fake.head)\"", count: 6_000),
        String(repeating: "password=\"x\"", count: 15_000),
        "token=\(Fake.head)," + String(repeating: "password=\"", count: 15_000),
        "token=\(Fake.head)," + String(repeating: "password=", count: 20_000),
        "password=\"\(Fake.head) " + String(repeating: "token='a ", count: 15_000) + "\"",
    ])
    func staysFastWithManyOverlappingKeys(text: String) {
        let elapsed = ContinuousClock().measure { _ = anonymizer.anonymize(text) }

        #expect(elapsed < .seconds(PerformanceBudget.limit(1)))
    }

    private func check(_ input: String, into failures: inout [String]) {
        let once = anonymizer.anonymize(input)
        if Fake.all.contains(where: once.contains) {
            failures.append("leak: \(input) -> \(once)")
        } else if anonymizer.anonymize(once) != once {
            failures.append("twice: \(input) -> \(once) -> \(anonymizer.anonymize(once))")
        }
    }
}
