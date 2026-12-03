import Foundation
import Testing

@testable import ClipKnotCore

/// The list of snippet languages and what storing, sorting and backups do with it.
@Suite struct SnippetLanguageTests {
    private static let expectedNames = [
        "C", "C#", "C++", "CSS", "Dockerfile", "Go", "HCL (Terraform)", "HTML", "INI", "Java",
        "JavaScript", "JSON", "Klartext", "Kotlin", "Markdown", "PHP", "PowerShell", "Python",
        "Ruby", "Rust", "SCSS", "Shell", "SQL", "Swift", "TOML", "TypeScript", "XML", "YAML",
    ]
    private static let originalLanguages: [SnippetLanguage] = [.shell, .sql, .yaml]

    @Test func everyLanguageIsOfferedInAlphabeticalOrder() {
        #expect(SnippetLanguage.allCases.map(\.displayName) == Self.expectedNames)
    }

    @Test func theMenuSectionsHoldEveryLanguageExactlyOnce() {
        #expect(SnippetLanguage.common == [.shell, .sql, .yaml, .json, .plaintext])
        let listed = SnippetLanguage.common + SnippetLanguage.others
        #expect(listed.count == SnippetLanguage.allCases.count)
        #expect(Set(listed) == Set(SnippetLanguage.allCases))
        #expect(
            SnippetLanguage.others
                == SnippetLanguage.allCases.filter { !SnippetLanguage.common.contains($0) })
    }

    /// The stored names are part of the database and of backups.
    @Test func theStoredNamesAreStable() {
        #expect(
            Set(SnippetLanguage.allCases.map(\.rawValue)) == [
                "shell", "sql", "yaml", "html", "css", "scss", "javascript", "typescript", "php",
                "python", "go", "swift", "json", "java", "kotlin", "c", "cpp", "csharp", "ruby",
                "rust", "xml", "toml", "ini", "markdown", "dockerfile", "hcl", "powershell",
                "plaintext",
            ])
    }

    @Test func theTileCodesAreShortAndDistinct() {
        let codes = SnippetLanguage.allCases.map(\.shortCode)
        #expect(Set(codes).count == codes.count)
        #expect(codes.allSatisfy { (1...4).contains($0.count) })
        #expect(Self.originalLanguages.map(\.shortCode) == ["SH", "SQL", "YML"])
    }

    @Test(arguments: SnippetLanguage.allCases)
    func aBackupRoundTripKeepsLanguageAndText(language: SnippetLanguage) throws {
        let source = try TemporaryDatabase()
        defer { source.remove() }
        let database = try source.open()
        let text = "first line  \n\tsecond = \"value\" <x>"
        _ = try SnippetStore(database: database).add(
            text: text, language: language, origin: .manual, appName: nil)

        let document = try DataExporter(database: database).document(includesBinary: false)
        #expect(document.snippets.first?.language == language.rawValue)

        let target = try TemporaryDatabase()
        defer { target.remove() }
        let targetDatabase = try target.open()
        _ = try BackupImporter(database: targetDatabase).run(document)
        let imported = try #require(try SnippetStore(database: targetDatabase).list(limit: 5).first)
        #expect(imported.language == language)
        #expect(imported.text == text)
    }

    /// Only shell, SQL and YAML have rules for what is a mere value. Code in another language
    /// merges only when it is the same text, so no snippet swallows a different one.
    @Test(arguments: SnippetLanguage.allCases)
    func otherLanguagesKeepEveryValueInTheShape(language: SnippetLanguage) {
        guard !Self.originalLanguages.contains(language) else { return }
        let first = "retries = 3\r\n  path = \"/etc/a\""
        #expect(SnippetShape.of(first, language: language) == "retries = 3\n  path = \"/etc/a\"")
        #expect(
            SnippetShape.hash(of: "a: 1", language: language)
                != SnippetShape.hash(of: "a: 2", language: language))
    }

    @Test(arguments: SnippetLanguage.allCases)
    func onlyShellSQLAndYAMLDeriveATopic(language: SnippetLanguage) {
        guard !Self.originalLanguages.contains(language) else { return }
        #expect(SnippetTopic.of("kind: Pod\nselect a from users", language: language) == nil)
    }
}
