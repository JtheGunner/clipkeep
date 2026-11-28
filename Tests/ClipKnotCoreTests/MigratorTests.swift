import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct MigratorTests {
    private func userVersion(_ database: Database) throws -> Int {
        try database.read { try $0.query("PRAGMA user_version") { Int($0.int(0)) } }.first ?? -1
    }

    @Test func freshDatabaseReachesLatestVersion() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }

        let database = try temp.open()

        #expect(try userVersion(database) == Schema.latestVersion)
        let tables = try database.read {
            try $0.query("SELECT name FROM sqlite_master WHERE type = 'table'") { $0.text(0) }
        }
        for name in ["contents", "copy_events", "sessions", "topics", "entities", "settings"] {
            #expect(tables.contains(name))
        }
    }

    @Test func runningTwiceIsIdempotent() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()

        try Schema.migrator.migrate(database)

        #expect(try userVersion(database) == Schema.latestVersion)
    }

    @Test func onlyPendingMigrationsRun() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open(migrated: false)
        let first = Migration(version: 1, statements: ["CREATE TABLE a (id INTEGER)"])
        let second = Migration(version: 2, statements: ["CREATE TABLE b (id INTEGER)"])
        try Migrator(migrations: [first]).migrate(database)

        try Migrator(migrations: [first, second]).migrate(database)

        #expect(try userVersion(database) == 2)
    }

    @Test func failingMigrationRollsBackAndKeepsVersion() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open(migrated: false)
        let broken = Migration(
            version: 1, statements: ["CREATE TABLE a (id INTEGER)", "THIS IS NOT SQL"])

        #expect(throws: DatabaseError.self) {
            try Migrator(migrations: [broken]).migrate(database)
        }

        #expect(try userVersion(database) == 0)
        let tables = try database.read {
            try $0.query("SELECT name FROM sqlite_master WHERE name = 'a'") { $0.text(0) }
        }
        #expect(tables.isEmpty)
    }

    @Test func stepRunsAfterTheStatements() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open(migrated: false)
        let migration = Migration(
            version: 1, statements: ["CREATE TABLE a (id INTEGER)"],
            step: { connection in try connection.execute("INSERT INTO a(id) VALUES (7)") })

        try Migrator(migrations: [migration]).migrate(database)

        #expect(try userVersion(database) == 1)
        let ids = try database.read { try $0.query("SELECT id FROM a") { $0.int(0) } }
        #expect(ids == [7])
    }

    @Test func failingStepRollsBackAndKeepsVersion() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open(migrated: false)
        try Migrator(migrations: Array(Schema.migrations.prefix(12))).migrate(database)
        let broken = Migration(
            version: 13, statements: ["CREATE TABLE a (id INTEGER)"],
            step: { _ in throw StepError.failed })

        #expect(throws: DatabaseError.self) {
            try Migrator(migrations: Array(Schema.migrations.prefix(12)) + [broken]).migrate(
                database)
        }

        #expect(try userVersion(database) == 12)
        let tables = try database.read {
            try $0.query("SELECT name FROM sqlite_master WHERE name = 'a'") { $0.text(0) }
        }
        #expect(tables.isEmpty)
    }

    /// The real migration 13, failing at its very end: everything it did is rolled back and the
    /// version 12 snippets table is left as it was.
    @Test func failingSnippetMigrationLeavesVersion12Intact() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open(migrated: false)
        let version12 = Array(Schema.migrations.prefix(12))
        try Migrator(migrations: version12).migrate(database)
        let text = "diff <(ls /a) <(ls /b)"
        try database.write { connection in
            try connection.execute(
                """
                INSERT INTO snippets
                    (text, hash, language, origin, app_name, search_text, created_at,
                     last_copied_at, copy_count)
                VALUES (?, ?, 'shell', 'auto', NULL, ?, 1, 2, 1)
                """,
                [.text(text), .text(ContentHashing.exactHash(text)), .text(SearchText.fold(text))])
        }
        let real = try #require(Schema.migrations.first { $0.version == 13 })
        #expect(real.version == 13)
        let broken = Migration(
            version: 13, statements: real.statements,
            step: { connection in
                try real.step?(connection)
                throw StepError.failed
            })

        #expect(throws: DatabaseError.self) {
            try Migrator(migrations: version12 + [broken]).migrate(database)
        }

        #expect(try userVersion(database) == 12)
        let (columns, tables, rows) = try database.read { connection in
            (
                try connection.query("SELECT name FROM pragma_table_info('snippets')") {
                    $0.text(0)
                },
                try connection.query(
                    """
                    SELECT name FROM sqlite_master
                    WHERE name IN ('snippet_variants', 'snippet_variant_seed', 'snippets_new')
                    UNION SELECT name FROM sqlite_temp_master
                    """
                ) { $0.text(0) },
                try connection.query("SELECT text, hash FROM snippets") {
                    [$0.text(0), $0.text(1)]
                }
            )
        }
        #expect(columns.contains("hash"))
        #expect(!columns.contains("shape_hash"))
        #expect(tables.isEmpty)
        #expect(rows == [[text, ContentHashing.exactHash(text)]])
    }

    private enum StepError: Error {
        case failed
    }
}

@Suite struct MigratorGuardTests {
    @Test func newerSchemaThanSupportedIsRejected() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        try database.write { try $0.execute("PRAGMA user_version = 99") }

        #expect(throws: DatabaseError.schemaTooNew(found: 99, supported: Schema.latestVersion)) {
            try Schema.migrator.migrate(database)
        }
    }
}

/// Migration 18 on a database copied from a Clipkeep installation.
@Suite struct LegacyImportSourceMigrationTests {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)
    private let safari = CopyContext(appBundleID: "com.apple.Safari", appName: "Safari")
    private let legacyImport = CopyContext(
        appBundleID: LegacyNames.importBundleID, appName: "Import", windowTitle: "notes.txt")

    private struct Fixture {
        let supportRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipknot-tests-\(UUID().uuidString)")
        let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        var legacyDirectory: URL {
            supportRoot.appendingPathComponent(LegacyNames.supportDirectory, isDirectory: true)
        }
        var newDatabase: URL {
            supportRoot.appendingPathComponent(AppInfo.supportDirectoryName, isDirectory: true)
                .appendingPathComponent(AppInfo.databaseFileName)
        }

        func legacyFiles() throws -> [String: Data] {
            let names = try FileManager.default.contentsOfDirectory(atPath: legacyDirectory.path)
            return try Dictionary(
                uniqueKeysWithValues: names.map {
                    ($0, try Data(contentsOf: legacyDirectory.appendingPathComponent($0)))
                })
        }
    }

    /// A Clipkeep database at the schema just before migration 18, closed again when this returns.
    private func writeLegacyDatabase(_ fixture: Fixture) throws {
        try FileManager.default.createDirectory(
            at: fixture.legacyDirectory, withIntermediateDirectories: true)
        let database = try Database(
            path: fixture.legacyDirectory.appendingPathComponent(LegacyNames.databaseFile).path,
            key: fixture.key)
        try Migrator(migrations: Array(Schema.migrations.prefix(17))).migrate(database)
        let store = ContentStore(database: database)
        let imported = try store.record(
            text: "imported text", copiedAt: base, context: legacyImport)
        _ = try store.record(
            text: "copied text", copiedAt: base.addingTimeInterval(1), context: safari)
        try database.write { connection in
            try connection.execute(
                """
                INSERT INTO feedback_events
                    (content_id, action, created_at, kind, app_bundle_id, importance, copy_count)
                VALUES (?, 'star', 1, 'text', ?, 1, 1)
                """,
                [.int(imported.contentID), .text(LegacyNames.importBundleID)])
        }
    }

    private func bundleIDs(_ database: Database) throws -> [String] {
        try database.read { connection in
            try connection.query(
                """
                SELECT app_bundle_id FROM copy_events
                UNION ALL SELECT app_bundle_id FROM feedback_events
                UNION ALL SELECT dominant_apps FROM sessions
                """
            ) { $0.text(0) }
        }
    }

    @Test func rewritesClipkeepImportsOnTheCopyOnly() throws {
        let fixture = Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.supportRoot) }
        try writeLegacyDatabase(fixture)
        let legacyBefore = try fixture.legacyFiles()
        #expect(try DataDirectoryMigration(supportRoot: fixture.supportRoot).run() == .copied)

        let database = try Database(path: fixture.newDatabase.path, key: fixture.key)
        try Schema.migrator.migrate(database)

        let values = try bundleIDs(database)
        #expect(values.allSatisfy { !$0.contains(LegacyNames.importBundleID) })
        #expect(values.filter { $0 == TextImporter.importBundleID }.count == 2)
        #expect(values.contains("com.apple.Safari"))
        #expect(values.contains { $0.contains("\"\(TextImporter.importBundleID)\"") })
        let sources = try ImportRemover(database: database).imports()
        #expect(sources.map(\.source) == ["notes.txt"])
        #expect(try fixture.legacyFiles() == legacyBefore)
    }

    /// Clipkeep 0.2.0 stopped at schema version 13, so its copies also pass through 14 to 17.
    @Test func rewritesImportsFromTheLastReleasedClipkeepSchema() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open(migrated: false)
        try Migrator(migrations: Array(Schema.migrations.prefix(13))).migrate(database)
        try database.write { connection in
            try connection.execute(
                """
                INSERT INTO contents
                    (id, hash, normalized_hash, text, search_text, kind, first_seen_at,
                     last_copied_at)
                VALUES (1, 'h', 'n', 'imported text', 'imported text', 'text', 1, 1)
                """)
            try connection.execute(
                """
                INSERT INTO copy_events (content_id, copied_at, app_bundle_id, app_name, window_title)
                VALUES (1, 1, ?, 'Import', 'notes.txt')
                """,
                [.text(LegacyNames.importBundleID)])
        }

        try Schema.migrator.migrate(database)

        let bundleIDs = try database.read { connection in
            try connection.query("SELECT app_bundle_id FROM copy_events") { $0.text(0) }
        }
        #expect(bundleIDs == [TextImporter.importBundleID])
        #expect(try ImportRemover(database: database).imports().map(\.source) == ["notes.txt"])
    }

    @Test func aSecondRunChangesNothing() throws {
        let fixture = Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.supportRoot) }
        try writeLegacyDatabase(fixture)
        _ = try DataDirectoryMigration(supportRoot: fixture.supportRoot).run()
        let database = try Database(path: fixture.newDatabase.path, key: fixture.key)
        try Schema.migrator.migrate(database)
        let once = try bundleIDs(database)

        try database.write { try LegacyImportSourceMigration.run($0) }

        #expect(try bundleIDs(database) == once)
    }
}
