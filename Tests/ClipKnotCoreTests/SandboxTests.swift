import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct SandboxTests {
    private func makeDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("clipknot-sandbox-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func theEnvironmentSwitchesTheSandboxOn() {
        let sandbox = try? Sandbox(environment: [Sandbox.environmentKey: "/tmp/clipknot-sandbox"])
        #expect(sandbox?.directory.path == "/tmp/clipknot-sandbox")
    }

    @Test func aNormalLaunchHasNoSandbox() throws {
        #expect(try Sandbox(environment: [:]) == nil)
    }

    @Test func aRelativeEmptyOrRootPathFailsClosed() {
        for path in ["data", "", "/"] {
            #expect(throws: Sandbox.SandboxError.invalidDirectory(path)) {
                try Sandbox(environment: [Sandbox.environmentKey: path])
            }
        }
    }

    @Test func theFirstOpenFillsTheDemoDataAndTheSecondKeepsIt() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sandbox = try #require(
            try Sandbox(environment: [Sandbox.environmentKey: directory.path]))
        let mode = try { () throws -> Int? in
            _ = try sandbox.openDatabase()
            return try FileManager.default.attributesOfItem(atPath: directory.path)[
                .posixPermissions] as? Int
        }()
        #expect(mode == 0o700)

        let first = try sandbox.openDatabase()
        let snippetCount = try SnippetStore(database: first).count()
        let noteCount = try NoteStore(database: first).all().count
        #expect(snippetCount > 0)
        #expect(noteCount == 2)

        let second = try sandbox.openDatabase()
        #expect(try SnippetStore(database: second).count() == snippetCount)
        #expect(try NoteStore(database: second).all().count == noteCount)
    }

    @Test func theDemoDataCoversTheCasesThatWentWrong() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = try #require(
            try Sandbox(environment: [Sandbox.environmentKey: directory.path])
        ).openDatabase()
        let clipboard = try database.read { connection in
            try connection.query("SELECT kind, text FROM contents") { ($0.text(0), $0.text(1)) }
        }
        #expect(clipboard.count == DemoData.copies.count + 1)
        #expect(clipboard.contains { $0.0 == ContentKind.image.rawValue })
        #expect(clipboard.contains { $0.0 == ContentKind.phone.rawValue })
        #expect(clipboard.contains { $0.0 == ContentKind.command.rawValue })
        let pasteboards = PasteboardStore(database: database)
        let work = try #require(try pasteboards.list().first { $0.name == "Arbeit" })
        let entries = try pasteboards.entries(in: work.id)
        #expect(entries.count == 2)
        #expect(try TemplateStore(database: database).list().count == DemoData.templates.count)
    }

    @Test func theKeyFileHoldsAStableThirtyTwoByteKeyOnlyTheOwnerCanRead() throws {
        let directory = makeDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileDatabaseKeyStore(url: directory.appendingPathComponent("database.key"))

        let key = try store.loadOrCreateKey()
        #expect(key.count == 32)
        #expect(try store.loadOrCreateKey() == key)
        let attributes = try FileManager.default.attributesOfItem(
            atPath: directory.appendingPathComponent("database.key").path)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
    }

    @Test func aDamagedKeyFileIsReportedInsteadOfReplaced() throws {
        let directory = makeDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("database.key")
        try Data([1, 2, 3]).write(to: file)
        #expect(throws: KeyStoreError.corruptKey) {
            try FileDatabaseKeyStore(url: file).loadOrCreateKey()
        }
    }

    @Test func theSandboxLoginItemNeverRegisters() throws {
        let service = SandboxLoginItemService()
        try service.setEnabled(true)
        #expect(service.status == .disabled)
    }

    @Test func theInMemoryVaultStoresReadsAndDeletes() throws {
        let vault = InMemorySecretVault()
        try vault.store("secret", key: "a")
        #expect(try vault.read(key: "a") == "secret")
        #expect(try vault.keys() == ["a"])
        try vault.delete(key: "a")
        try vault.delete(key: "a")
        #expect(try vault.read(key: "a") == nil)
    }
}
