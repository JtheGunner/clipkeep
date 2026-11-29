import Foundation
import Security
import Testing

@testable import ClipKnotCore

@Suite struct LegacyMigrationTests {
    private let fileManager = FileManager.default

    /// A temporary support root plus Keychain services unique to one test.
    private struct Fixture {
        let root: URL
        let legacyService: String
        let legacy: KeychainDatabaseKeyStore
        let current: KeychainDatabaseKeyStore

        init() throws {
            let id = UUID().uuidString
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("legacy-migration-\(id)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            legacyService = "li.wuermli.clipkeep.tests.\(id)"
            legacy = KeychainDatabaseKeyStore(service: legacyService, account: "test-key")
            current = KeychainDatabaseKeyStore(
                service: "li.wuermli.clipknot.tests.\(id)", account: "test-key")
        }

        var legacyDatabase: URL {
            root.appendingPathComponent(LegacyNames.supportDirectory, isDirectory: true)
                .appendingPathComponent(LegacyNames.databaseFile)
        }

        var newDirectory: URL {
            root.appendingPathComponent(AppInfo.supportDirectoryName, isDirectory: true)
        }

        var newDatabase: URL {
            newDirectory.appendingPathComponent(AppInfo.databaseFileName)
        }

        func migration(legacyAppRunning: Bool = false) -> LegacyMigration {
            LegacyMigration(
                supportRoot: root, legacyKeyStore: legacy, currentKeyStore: current,
                isLegacyAppRunning: { legacyAppRunning })
        }

        /// Writes an encrypted, migrated database at `url` holding one settings row.
        func writeDatabase(at url: URL, key: Data, value: String) throws {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let database = try Database(path: url.path, key: key)
            try Schema.migrator.migrate(database)
            try database.write {
                try $0.execute("INSERT INTO settings VALUES ('marker', '\(value)')")
            }
        }

        /// Replaces the legacy key with an item of the wrong length, so any read of it throws.
        func corruptLegacyItem() throws {
            try legacy.delete()
            let attributes: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: legacyService,
                kSecAttrAccount as String: "test-key",
                kSecValueData as String: Data(repeating: 9, count: 5),
            ]
            let status = SecItemAdd(attributes as CFDictionary, nil)
            guard status == errSecSuccess else { throw KeyStoreError.keychain(status) }
        }

        func cleanUp() {
            try? legacy.delete()
            try? current.delete()
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? FileManager.default.removeItem(at: root)
        }
    }

    /// The bytes of every legacy database file, keyed by file name.
    private func legacyDatabaseFiles(of fixture: Fixture) throws -> [String: Data] {
        let directory = fixture.legacyDatabase.deletingLastPathComponent()
        var files: [String: Data] = [:]
        for name in try fileManager.contentsOfDirectory(atPath: directory.path) {
            files[name] = try Data(contentsOf: directory.appendingPathComponent(name))
        }
        return files
    }

    private func readMarker(at url: URL, key: Data) throws -> [String] {
        try Database(path: url.path, key: key).read {
            try $0.query("SELECT value FROM settings WHERE key = 'marker'") { $0.text(0) }
        }
    }

    @Test func copiesDatabaseAndKeySoTheOldClipboardStaysReadable() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")

        try fixture.migration().run()

        let migratedKey = try fixture.current.loadExistingKey()
        #expect(migratedKey == legacyKey)
        #expect(try readMarker(at: fixture.newDatabase, key: migratedKey) == ["old"])
        #expect(fileManager.fileExists(atPath: fixture.legacyDatabase.path))
        #expect(try fixture.legacy.loadExistingKey() == legacyKey)
    }

    @Test func refusesWhileTheLegacyAppRunsBeforeTouchingAnything() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")
        let legacyBytes = try Data(contentsOf: fixture.legacyDatabase)

        #expect(throws: LegacyMigrationError.legacyAppRunning) {
            try fixture.migration(legacyAppRunning: true).run()
        }

        #expect(try Data(contentsOf: fixture.legacyDatabase) == legacyBytes)
        #expect(!fileManager.fileExists(atPath: fixture.newDirectory.path))
        #expect(throws: KeyStoreError.missingKey) { try fixture.current.loadExistingKey() }
    }

    @Test func refusesWhileTheLegacyAppRunsAndOnlyTheKeyIsPending() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        _ = try fixture.legacy.loadOrCreateKey()

        #expect(throws: LegacyMigrationError.legacyAppRunning) {
            try fixture.migration(legacyAppRunning: true).run()
        }

        #expect(throws: KeyStoreError.missingKey) { try fixture.current.loadExistingKey() }
    }

    @Test func runningLegacyAppDoesNotBlockAFreshInstall() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        try fixture.migration(legacyAppRunning: true).run()

        #expect(!fileManager.fileExists(atPath: fixture.newDirectory.path))
        #expect(throws: KeyStoreError.missingKey) { try fixture.current.loadExistingKey() }
    }

    @Test func oldDatabaseWithoutAnyKeyIsNotCopied() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let orphanKey = Data(repeating: 3, count: 32)
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: orphanKey, value: "old")

        #expect(throws: LegacyMigrationError.legacyKeyMissing) { try fixture.migration().run() }

        #expect(!fileManager.fileExists(atPath: fixture.newDatabase.path))
        #expect(throws: KeyStoreError.missingKey) { try fixture.current.loadExistingKey() }
    }

    @Test func oldKeyWithoutDatabaseIsCopiedAndNoKeyIsInvented() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()

        try fixture.migration().run()

        #expect(try fixture.current.loadExistingKey() == legacyKey)
        #expect(!fileManager.fileExists(atPath: fixture.newDatabase.path))
    }

    @Test func existingNewDatabaseIsLeftUntouched() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")
        let currentKey = try fixture.current.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.newDatabase, key: currentKey, value: "new")
        let bytesBefore = try Data(contentsOf: fixture.newDatabase)

        try fixture.migration().run()

        #expect(try Data(contentsOf: fixture.newDatabase) == bytesBefore)
        #expect(try fixture.current.loadExistingKey() == currentKey)
        #expect(try readMarker(at: fixture.newDatabase, key: currentKey) == ["new"])
    }

    @Test func failedCopyThrowsAndLeavesNoPartialDatabase() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")
        try fileManager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: fixture.root.path)

        #expect(throws: DataDirectoryMigrationError.self) { try fixture.migration().run() }

        #expect(!fileManager.fileExists(atPath: fixture.newDirectory.path))
        let leftovers = try fileManager.contentsOfDirectory(atPath: fixture.root.path)
        #expect(leftovers == [LegacyNames.supportDirectory])
    }

    @Test func retryAfterAFailedCopyFinishesTheMigration() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")
        try fileManager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: fixture.root.path)
        #expect(throws: DataDirectoryMigrationError.self) { try fixture.migration().run() }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.root.path)

        try fixture.migration().run()

        let migratedKey = try fixture.current.loadExistingKey()
        #expect(try readMarker(at: fixture.newDatabase, key: migratedKey) == ["old"])
    }

    @Test func secondRunIsANoOpThatNeverReadsTheLegacyItem() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")
        try fixture.migration().run()
        let bytesAfterFirstRun = try Data(contentsOf: fixture.newDatabase)
        // Any read of the legacy item would now throw `corruptKey`.
        try fixture.corruptLegacyItem()
        #expect(throws: KeyStoreError.corruptKey) { try fixture.legacy.loadExistingKey() }

        try fixture.migration().run()
        // Nothing is pending, so a running legacy app does not block the launch either.
        try fixture.migration(legacyAppRunning: true).run()

        #expect(try Data(contentsOf: fixture.newDatabase) == bytesAfterFirstRun)
        #expect(try fixture.current.loadExistingKey() == legacyKey)
    }

    @Test func oldDatabaseThatTheCurrentKeyCannotOpenIsNotInstalled() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")
        let legacyFiles = try legacyDatabaseFiles(of: fixture)
        _ = try fixture.current.loadOrCreateKey()
        // The ruling forbids reading the legacy item once a current key exists; a read would
        // now throw `corruptKey` instead of the mismatch.
        try fixture.corruptLegacyItem()

        #expect(throws: LegacyMigrationError.databaseKeyMismatch) {
            try fixture.migration().run()
        }

        #expect(!fileManager.fileExists(atPath: fixture.newDatabase.path))
        #expect(try legacyDatabaseFiles(of: fixture) == legacyFiles)
        #expect(
            try fileManager.contentsOfDirectory(atPath: fixture.root.path)
                == [LegacyNames.supportDirectory])
    }

    @Test func removingTheMismatchedCurrentKeyLetsTheNextRunMigrate() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")
        _ = try fixture.current.loadOrCreateKey()
        #expect(throws: LegacyMigrationError.databaseKeyMismatch) {
            try fixture.migration().run()
        }

        try fixture.current.delete()
        try fixture.migration().run()

        let migratedKey = try fixture.current.loadExistingKey()
        #expect(migratedKey == legacyKey)
        #expect(try readMarker(at: fixture.newDatabase, key: migratedKey) == ["old"])
    }

    @Test func keyMismatchErrorNamesTheKeychainEntryToRemove() throws {
        let description = try #require(LegacyMigrationError.databaseKeyMismatch.errorDescription)
        #expect(description.contains("Clipkeep"))
        #expect(description.contains(AppInfo.bundleIdentifier))
        #expect(description.contains("database-key"))
        #expect(description.contains("neu starten"))
    }

    @Test func legacyKeyMissingErrorExplainsWhyTheClipboardCannotOpen() throws {
        let description = try #require(LegacyMigrationError.legacyKeyMissing.errorDescription)
        #expect(description.contains("Clipkeep"))
        #expect(description.contains("Schlüsselbund"))
        #expect(
            CaptureProblem.detailText(for: LegacyMigrationError.legacyKeyMissing) == description)
    }

    @Test func longMigrationMessagesGetAShortMenuTitleAndTheFullDialogText() {
        for error in [LegacyMigrationError.legacyKeyMissing, .databaseKeyMismatch] {
            let title = CaptureProblem.menuText(for: error)
            #expect(title.hasPrefix("Aufzeichnung inaktiv: "))
            #expect(title.hasSuffix("Details …"))
            #expect(title.count <= 60)
            #expect(CaptureProblem.detailText(for: error) == error.errorDescription)
        }
    }

    @Test func shortAndGenericProblemsHaveNoDialogText() {
        #expect(CaptureProblem.detailText(for: LegacyMigrationError.legacyAppRunning) == nil)
        #expect(CaptureProblem.detailText(for: KeyStoreError.missingKey) == nil)
    }

    @Test func legacyAppRunningErrorTellsTheUserWhatToDo() throws {
        let description = try #require(LegacyMigrationError.legacyAppRunning.errorDescription)
        #expect(description.contains("Clipkeep"))
        #expect(description.contains("beenden"))
        #expect(description.contains(AppInfo.name))
    }

    @Test func captureProblemShowsTheMigrationReason() {
        let text = CaptureProblem.menuText(for: LegacyMigrationError.legacyAppRunning)
        #expect(text.hasPrefix("Aufzeichnung inaktiv: "))
        #expect(text.contains(LegacyMigrationError.legacyAppRunning.errorDescription ?? "-"))
    }

    private final class CallCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var calls = 0
        var count: Int { lock.withLock { calls } }
        func increment() { lock.withLock { calls += 1 } }
    }

    private func migrationCountingExplanations(
        _ fixture: Fixture, into counter: CallCounter
    ) -> LegacyMigration {
        LegacyMigration(
            supportRoot: fixture.root, legacyKeyStore: fixture.legacy,
            currentKeyStore: fixture.current, isLegacyAppRunning: { false },
            willReadLegacyKeychain: { counter.increment() })
    }

    @Test func explainsBeforeReadingTheLegacyKeyWhenAMigrationIsPending() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")
        let counter = CallCounter()
        let migration = migrationCountingExplanations(fixture, into: counter)

        try migration.run()
        #expect(counter.count == 1)

        try migration.run()
        #expect(counter.count == 1)
    }

    @Test func explainsWhenOnlyTheKeyIsPending() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let legacyKey = try fixture.legacy.loadOrCreateKey()
        try fixture.writeDatabase(at: fixture.legacyDatabase, key: legacyKey, value: "old")
        try fixture.writeDatabase(
            at: fixture.newDatabase, key: Data(repeating: 3, count: 32), value: "new")
        let counter = CallCounter()

        try migrationCountingExplanations(fixture, into: counter).run()

        #expect(counter.count == 1)
        #expect(try fixture.current.loadExistingKey() == legacyKey)
    }

    @Test func staysSilentWhileTheLegacyAppRuns() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        _ = try fixture.legacy.loadOrCreateKey()
        let counter = CallCounter()
        let migration = LegacyMigration(
            supportRoot: fixture.root, legacyKeyStore: fixture.legacy,
            currentKeyStore: fixture.current, isLegacyAppRunning: { true },
            willReadLegacyKeychain: { counter.increment() })

        #expect(throws: LegacyMigrationError.legacyAppRunning) { try migration.run() }

        #expect(counter.count == 0)
    }

    @Test func staysSilentWhenTheLegacyKeyIsMissing() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        try fixture.writeDatabase(
            at: fixture.legacyDatabase, key: Data(repeating: 4, count: 32), value: "old")
        let counter = CallCounter()

        #expect(throws: LegacyMigrationError.legacyKeyMissing) {
            try migrationCountingExplanations(fixture, into: counter).run()
        }

        #expect(counter.count == 0)
    }

    private struct TranslatedMarker: Error, Equatable {}

    @Test func translatesOnlyErrorsFromTheLegacyItem() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        try fixture.corruptLegacyItem()

        // The corrupt item is read as the legacy key: translated.
        #expect(throws: TranslatedMarker()) {
            try DatabaseKeyMigration(
                legacy: fixture.legacy, current: fixture.current,
                translateLegacyError: { _ in TranslatedMarker() }
            ).run()
        }
        // The same item as the current key: the error passes through untranslated.
        #expect(throws: KeyStoreError.corruptKey) {
            try DatabaseKeyMigration(
                legacy: fixture.current, current: fixture.legacy,
                translateLegacyError: { _ in TranslatedMarker() }
            ).run()
        }
    }

    @Test func staysSilentOnAFreshInstall() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let counter = CallCounter()

        try migrationCountingExplanations(fixture, into: counter).run()

        #expect(counter.count == 0)
    }

    @Test func translatesDeclinedAndCancelledKeychainPrompts() {
        for status in [errSecUserCanceled, errSecAuthFailed] {
            let error = LegacyMigration.translated(KeyStoreError.keychain(status))
            #expect(error as? LegacyMigrationError == .keychainAccessDenied)
        }
    }

    @Test func leavesOtherKeychainErrorsUntouched() {
        #expect(
            LegacyMigration.translated(KeyStoreError.keychain(errSecInteractionNotAllowed))
                as? KeyStoreError == .keychain(errSecInteractionNotAllowed))
        #expect(
            LegacyMigration.translated(KeyStoreError.corruptKey) as? KeyStoreError
                == .corruptKey)
    }

    @Test func deniedKeychainAccessShowsTheRestartHintInTheMenu() {
        #expect(
            CaptureProblem.menuText(for: LegacyMigrationError.keychainAccessDenied)
                == "Aufzeichnung inaktiv: Zugriff erlauben und ClipKnot neu starten")
    }

    @Test func captureProblemKeepsTheGenericTextForOtherErrors() {
        #expect(
            CaptureProblem.menuText(for: KeyStoreError.missingKey)
                == "Aufzeichnung inaktiv: Datenbank oder Einstellungen nicht lesbar")
    }
}
