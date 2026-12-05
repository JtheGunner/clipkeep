import Foundation
import Testing

@testable import ClipKnotCore

/// Fake values are assembled at runtime so no secret-shaped literal sits in the repository.
private enum Fake {
    /// Long and mixed enough for the key/value rule on its own.
    static let head = "Abc" + "123!x"
    static let tail = "RestOf" + "It99"
    static let phrase = "Tr0ub" + "4dor"
    static let github = "gh" + "p_" + String(repeating: "aB3dE5fG7hJ9", count: 3)
    static let aws = "AK" + "IA" + "ABCDEFGH234567AB"
    static let entropy = "Zq7mK2pX9vL4" + "nR8tW3yB6cD1" + "fG5hJ0sA7eU2"
    static let long = String(repeating: "aB3dE5fG7h", count: 120)
}

private struct Case: Sendable, CustomTestStringConvertible {
    let input: String
    let expected: String

    init(_ input: String, _ expected: String) {
        self.input = input
        self.expected = expected
    }

    var testDescription: String { String(input.prefix(80)) }
}

private let unquoted: [Case] = [
    Case("DB_PASSWORD=\(Fake.head);\(Fake.tail)", "DB_PASSWORD=<VALUE>"),
    Case("DB_PASSWORD=\(Fake.head),\(Fake.tail)", "DB_PASSWORD=<VALUE>"),
    Case("DB_PASSWORD=\(Fake.head)&\(Fake.tail)", "DB_PASSWORD=<VALUE>"),
    Case("DB_PASSWORD=\(Fake.head)\"\(Fake.tail)", "DB_PASSWORD=<VALUE>"),
    Case("DB_PASSWORD=\(Fake.head)'\(Fake.tail)", "DB_PASSWORD=<VALUE>"),
    Case("DB_PASSWORD=\(Fake.head)\"\(Fake.tail)\" run", "DB_PASSWORD=<VALUE> run"),
    Case("DB_PASSWORD=\(Fake.head)\\\"\(Fake.tail) run", "DB_PASSWORD=<VALUE> run"),
    Case("DB_PASSWORD=\(Fake.long) run", "DB_PASSWORD=<VALUE> run"),
    Case("DB_PASSWORD=\(Fake.head);\(Fake.long)\nls", "DB_PASSWORD=<VALUE>\nls"),
]

private let quoted: [Case] = [
    Case("DB_PASSWORD=\"\(Fake.phrase) correct horse\"", "DB_PASSWORD=\"<VALUE>\""),
    Case("DB_PASSWORD='\(Fake.phrase) correct horse' run", "DB_PASSWORD='<VALUE>' run"),
    Case("DB_PASSWORD=\"\(Fake.head);\(Fake.tail)\"", "DB_PASSWORD=\"<VALUE>\""),
    Case("DB_PASSWORD=\"\(Fake.head),\(Fake.tail)\"", "DB_PASSWORD=\"<VALUE>\""),
    Case("DB_PASSWORD=\"\(Fake.head)'s \(Fake.tail)\"", "DB_PASSWORD=\"<VALUE>\""),
    Case("DB_PASSWORD='\(Fake.head)\" \(Fake.tail)'", "DB_PASSWORD='<VALUE>'"),
    Case("DB_PASSWORD=\"\(Fake.head)\\\" \(Fake.tail)\"", "DB_PASSWORD=\"<VALUE>\""),
    Case("DB_PASSWORD='\(Fake.head)\\' \(Fake.tail)'", "DB_PASSWORD='<VALUE>'"),
    Case("SET password='\(Fake.head)'' \(Fake.tail)';", "SET password='<VALUE>';"),
    Case("DB_PASSWORD=\"\(Fake.head)\n\(Fake.tail)\"\nls", "DB_PASSWORD=\"<VALUE>\"\nls"),
    Case("DB_PASSWORD=\"\(Fake.head)\"\(Fake.tail) run", "DB_PASSWORD=\"<VALUE>\" run"),
    Case("DB_PASSWORD=\"\(Fake.head) \(Fake.tail)\nls -la", "DB_PASSWORD=\"<VALUE>\nls -la"),
    Case("DB_PASSWORD='\(Fake.head) \(Fake.tail)", "DB_PASSWORD='<VALUE>"),
    Case("DB_PASSWORD=\"\(Fake.long) \(Fake.long)\"", "DB_PASSWORD=\"<VALUE>\""),
    Case("PASSWORD=\"abc defgh1234\"", "PASSWORD=\"<VALUE>\""),
    Case(
        "{\"password\": \"\(Fake.head) \(Fake.tail)\", \"user\": \"x\"}",
        "{\"password\": \"<VALUE>\", \"user\": \"x\"}"),
    Case("<add password=\"\(Fake.head) \(Fake.tail)\"/>", "<add password=\"<VALUE>\"/>"),
    Case(
        "curl -H \"x-token: '\(Fake.head) \(Fake.tail)'\" url",
        "curl -H \"x-token: '<VALUE>'\" url"),
]

private let surroundings: [Case] = [
    Case(
        "curl -H 'Authorization: Bearer \(Fake.head);\(Fake.tail)' https://example.com",
        "curl -H 'Authorization: Bearer <VALUE>' https://example.com"),
    Case(
        "curl -H \"X-Api-Key: \(Fake.head)\" https://example.com",
        "curl -H \"X-Api-Key: <VALUE>\" https://example.com"),
    Case(
        "curl -d 'user=a&password=\(Fake.head)' url", "curl -d 'user=a&password=<VALUE>' url"),
    Case("password: \(Fake.head) \(Fake.tail)", "password: <VALUE>"),
    Case(
        "db:\n  - password: \(Fake.head) \(Fake.tail) # rotate\n  user: a",
        "db:\n  - password: <VALUE> # rotate\n  user: a"),
    Case(
        "[db]\npassword = \(Fake.head) \(Fake.tail)\r\nuser = a",
        "[db]\npassword = <VALUE>\r\nuser = a"),
    Case("db password: \(Fake.head) now", "db password: <VALUE> now"),
]

private let specificRules: [Case] = [
    Case("export GITHUB_TOKEN=\(Fake.github)", "export GITHUB_TOKEN=<GITHUB_TOKEN>"),
    Case("TOKEN=\"\(Fake.github)\"", "TOKEN=\"<GITHUB_TOKEN>\""),
    Case("export GITHUB_TOKEN=\(Fake.github);\(Fake.tail)", "export GITHUB_TOKEN=<VALUE>"),
    Case("TOKEN=\"\(Fake.github) \(Fake.tail)\"", "TOKEN=\"<VALUE>\""),
    Case("api_key=\(Fake.aws).\(Fake.tail)", "api_key=<VALUE>"),
    Case("api_token=\(Fake.entropy)(\(Fake.tail))", "api_token=<VALUE>"),
    Case("token: \(Fake.github) \(Fake.tail)", "token: <VALUE>"),
]

private let harmless: [String] = [
    "echo \"Password: \"; read -s DB_PASS_INPUT",
    "grep -r 'password=\"' Sources/Main",
    "read -p 'Enter password: ' PW && echo Done",
    "password: Enter your password",
    "password: \"\",\nuser: \"Someone Else\"",
    "DB_PASSWORD=<VALUE> ./scripts/test.sh --filter Core",
    "export PASSWORD=<VALUE>; echo done",
    "curl -H 'Authorization: Bearer <VALUE>' https://example.com",
    "{\"password\": \"<VALUE>\", \"user\": \"x\"}",
    "token: <GITHUB_TOKEN> # from CI",
    // The first fragment is too short to be detected: unquoted values are then left alone.
    "PASSWORD=abc;defgh1234",
]

@Suite struct SnippetAnonymizerValueTests {
    private let anonymizer = SnippetAnonymizer()

    @Test(arguments: unquoted + quoted + surroundings + specificRules)
    fileprivate func replacesTheWholeValue(sample: Case) {
        let once = anonymizer.anonymize(sample.input)

        #expect(once == sample.expected)
        #expect(anonymizer.anonymize(once) == once)
        #expect(SecretDetector().detect(in: once).isEmpty)
    }

    @Test(arguments: harmless)
    func leavesTextWithoutAValueUnchanged(text: String) {
        #expect(anonymizer.anonymize(text) == text)
    }

    @Test(arguments: [
        ("\(Fake.head)", "DB_PASSWORD=\(Fake.head);\(Fake.tail)"),
        ("\(Fake.head);\(Fake.tail)", "DB_PASSWORD=\(Fake.head);\(Fake.tail)"),
        ("\(Fake.phrase) correct horse", "DB_PASSWORD=\"\(Fake.phrase) correct horse\""),
    ])
    func keepsValuesTheUserAllowed(allowed: String, text: String) {
        let anonymizer = SnippetAnonymizer(
            detector: SecretDetector(allowedHashes: [ContentHashing.exactHash(allowed)]))

        #expect(anonymizer.anonymize(text) == text)
    }

    /// A value is first judged by its fragment, so allowing exactly the fragment shows where it
    /// ends: at whitespace (also beyond ASCII), a quote, `,` or `;`, or at the length limit.
    @Test(arguments: [
        " ", "\t", "\n", "\r", "\u{0B}", "\u{0C}", "\u{85}", "\u{A0}", "\u{2028}", "\u{3000}",
        "\"", "'", ",", ";",
    ])
    func endsTheFirstFragmentAtATerminator(terminator: String) {
        let anonymizer = SnippetAnonymizer(
            detector: SecretDetector(allowedHashes: [ContentHashing.exactHash(Fake.head)]))
        let text = "DB_PASSWORD=\(Fake.head)\(terminator)\(Fake.tail)"

        #expect(anonymizer.anonymize(text) == text)
    }

    @Test func endsTheFirstFragmentAtTheLengthLimit() {
        let fragment = String(Fake.long.prefix(SecretDetector.maximumValueLength))
        let anonymizer = SnippetAnonymizer(
            detector: SecretDetector(allowedHashes: [ContentHashing.exactHash(fragment)]))
        let text = "DB_PASSWORD=\(Fake.long) run"

        #expect(anonymizer.anonymize(text) == text)
    }

    @Test(arguments: [
        Case("DB_PASSWORD=<VALUE>;\(Fake.tail)", "DB_PASSWORD=<VALUE>"),
        Case("DB_PASSWORD=\"<VALUE> correct horse\"", "DB_PASSWORD=\"<VALUE>\""),
        Case("DB_PASSWORD='<VALUE>'\(Fake.tail) run", "DB_PASSWORD='<VALUE>' run"),
        Case("DB_PASSWORD=<VALUE>\"\(Fake.tail)\" run", "DB_PASSWORD=<VALUE> run"),
        Case("TOKEN=<GITHUB_TOKEN>.\(Fake.tail)", "TOKEN=<VALUE>"),
        Case("password: <VALUE> \(Fake.tail) # note", "password: <VALUE> # note"),
        Case(
            "curl -H 'Authorization: Bearer <VALUE>;\(Fake.tail)' url",
            "curl -H 'Authorization: Bearer <VALUE>' url"),
    ])
    fileprivate func removesStoredRemainders(sample: Case) {
        let cleaned = anonymizer.removingRemainders(from: sample.input)

        #expect(cleaned == sample.expected)
        #expect(anonymizer.removingRemainders(from: cleaned) == cleaned)
        #expect(anonymizer.anonymize(sample.input) == sample.expected)
    }

    @Test(arguments: harmless + ["DB_PASSWORD=hunter2" + "hunter2", "deploy \(Fake.entropy)"])
    func removingRemaindersTouchesOnlyRemainders(text: String) {
        #expect(anonymizer.removingRemainders(from: text) == text)
    }

    @Test func removesLowerCasedPlaceholderRemaindersOnlyWhenAsked() {
        let topic = "db_password=<value>;\(Fake.tail.lowercased())"

        #expect(anonymizer.removingRemainders(from: topic) == topic)
        #expect(
            anonymizer.removingRemainders(from: topic, ignoringPlaceholderCase: true)
                == "db_password=<VALUE>")
    }

    @Test(arguments: [
        String(repeating: "password=\(Fake.head);", count: 8_000),
        String(repeating: "password=", count: 20_000),
        String(repeating: "password=\"x(", count: 15_000),
        String(repeating: "password='' ", count: 15_000),
        "password=\"" + String(repeating: "password=''a ", count: 15_000),
        String(repeating: "a \"b' ", count: 30_000) + "password=\(Fake.head)",
        String(repeating: " ", count: 100_000) + String(repeating: "- ", count: 20_000)
            + "password: \(Fake.head)",
    ])
    func staysFastOnLargeInput(text: String) {
        let elapsed = ContinuousClock().measure { _ = anonymizer.anonymize(text) }

        #expect(elapsed < .seconds(PerformanceBudget.limit(1)))
    }
}
