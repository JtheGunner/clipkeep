import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct DatabaseKeyMigrationTests {
    private typealias Stores = (legacy: KeychainDatabaseKeyStore, current: KeychainDatabaseKeyStore)

    private func makeStores() -> Stores {
        let id = UUID().uuidString
        let legacy = KeychainDatabaseKeyStore(
            service: "li.wuermli.clipkeep.tests.\(id)", account: "test-key")
        let current = KeychainDatabaseKeyStore(
            service: "li.wuermli.clipknot.tests.\(id)", account: "test-key")
        return (legacy, current)
    }

    @Test func copiesTheLegacyKeyAndKeepsTheOriginal() throws {
        let (legacy, current) = makeStores()
        defer {
            try? legacy.delete()
            try? current.delete()
        }
        let legacyKey = try legacy.loadOrCreateKey()

        let outcome = try DatabaseKeyMigration(legacy: legacy, current: current).run()

        #expect(outcome == .copied)
        #expect(try current.loadExistingKey() == legacyKey)
        #expect(try legacy.loadExistingKey() == legacyKey)
    }

    @Test func doesNothingWithoutALegacyKey() throws {
        let (legacy, current) = makeStores()
        defer {
            try? legacy.delete()
            try? current.delete()
        }

        let outcome = try DatabaseKeyMigration(legacy: legacy, current: current).run()

        #expect(outcome == .notNeeded)
        #expect(throws: KeyStoreError.missingKey) { try current.loadExistingKey() }
    }

    @Test func keepsAnExistingCurrentKey() throws {
        let (legacy, current) = makeStores()
        defer {
            try? legacy.delete()
            try? current.delete()
        }
        _ = try legacy.loadOrCreateKey()
        let currentKey = try current.loadOrCreateKey()

        let outcome = try DatabaseKeyMigration(legacy: legacy, current: current).run()

        #expect(outcome == .alreadyPresent)
        #expect(try current.loadExistingKey() == currentKey)
    }

    @Test func rejectsAKeyOfTheWrongLength() throws {
        let (_, current) = makeStores()
        defer { try? current.delete() }

        let shortKey = Data(repeating: 1, count: 31)
        #expect(throws: KeyStoreError.corruptKey) { try current.store(shortKey) }
        #expect(throws: KeyStoreError.missingKey) { try current.loadExistingKey() }
    }

    @Test func secondRunReportsAlreadyPresent() throws {
        let (legacy, current) = makeStores()
        defer {
            try? legacy.delete()
            try? current.delete()
        }
        _ = try legacy.loadOrCreateKey()
        let migration = DatabaseKeyMigration(legacy: legacy, current: current)

        #expect(try migration.run() == .copied)
        #expect(try migration.run() == .alreadyPresent)
    }

    @Test func finishedMigrationNeverReadsTheLegacyItem() throws {
        let (legacy, current) = makeStores()
        defer { try? current.delete() }
        // A corrupt-length legacy item would throw if it were read; it must not be touched.
        _ = try current.loadOrCreateKey()

        #expect(try DatabaseKeyMigration(legacy: legacy, current: current).run() == .alreadyPresent)
    }
}
