import AppKit
import ClipKnotCore
import Foundation

/// Opens the encrypted clipboard history database in Application Support. The key lives in the Keychain.
enum AppDatabase {
    /// Runs the Clipkeep migration first. A migration error is thrown before any key is loaded or
    /// created, so a failed migration is retried on the next launch instead of being replaced by
    /// an empty database with a fresh key.
    static func open(keyStore: KeychainDatabaseKeyStore = KeychainDatabaseKeyStore()) throws
        -> Database
    {
        // A developer run with its own data: no Keychain, no real data (see `Sandbox`).
        if let sandbox = try Sandbox(environment: ProcessInfo.processInfo.environment) {
            return try sandbox.openDatabase()
        }
        let supportRoot = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
            create: true)
        try LegacyMigration(
            supportRoot: supportRoot,
            legacyKeyStore: KeychainDatabaseKeyStore(service: LegacyNames.bundleIdentifier),
            currentKeyStore: keyStore,
            isLegacyAppRunning: {
                !NSRunningApplication.runningApplications(
                    withBundleIdentifier: LegacyNames.bundleIdentifier
                ).isEmpty
            },
            willReadLegacyKeychain: { LegacyKeychainExplanation.showOnce() }
        ).run()

        let directory = supportRoot.appendingPathComponent(
            AppInfo.supportDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        // An existing directory keeps its old permissions unless they are set again.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let database = try Database(
            path: directory.appendingPathComponent(AppInfo.databaseFileName).path,
            key: try keyStore.loadOrCreateKey())
        try Schema.migrator.migrate(database)
        return database
    }
}
