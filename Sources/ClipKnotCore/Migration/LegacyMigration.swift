import Foundation

public enum LegacyMigrationError: Error, Equatable, LocalizedError {
    case legacyAppRunning

    public var errorDescription: String? {
        switch self {
        case .legacyAppRunning:
            "Clipkeep läuft noch. Bitte Clipkeep beenden und \(AppInfo.name) neu starten."
        }
    }
}

/// Carries a Clipkeep installation over to ClipKnot at launch, before the database opens:
/// first the database key, then the data directory, so a failed key step never leaves a copied
/// database without its key. Nothing under the old names is changed, so a failed run is simply
/// retried on the next launch.
public struct LegacyMigration {
    private let supportRoot: URL
    private let legacyKeyStore: KeychainDatabaseKeyStore
    private let currentKeyStore: KeychainDatabaseKeyStore
    private let isLegacyAppRunning: @Sendable () -> Bool

    public init(
        supportRoot: URL, legacyKeyStore: KeychainDatabaseKeyStore,
        currentKeyStore: KeychainDatabaseKeyStore,
        isLegacyAppRunning: @escaping @Sendable () -> Bool
    ) {
        self.supportRoot = supportRoot
        self.legacyKeyStore = legacyKeyStore
        self.currentKeyStore = currentKeyStore
        self.isLegacyAppRunning = isLegacyAppRunning
    }

    public func run() throws {
        let databaseIsPending = isDatabaseCopyPending()
        guard try databaseIsPending || isKeyCopyPending() else { return }
        // Copying while the old app writes could capture an inconsistent WAL.
        if isLegacyAppRunning() { throw LegacyMigrationError.legacyAppRunning }

        _ = try DatabaseKeyMigration(legacy: legacyKeyStore, current: currentKeyStore).run()
        if databaseIsPending {
            // Without a key the copy would be unreadable; never let a new key be generated for it.
            _ = try currentKeyStore.loadExistingKey()
        }
        _ = try DataDirectoryMigration(supportRoot: supportRoot).run()
    }

    private func isDatabaseCopyPending() -> Bool {
        let fileManager = FileManager.default
        let legacyDatabase =
            supportRoot
            .appendingPathComponent(LegacyNames.supportDirectory, isDirectory: true)
            .appendingPathComponent(LegacyNames.databaseFile)
        let newDatabase =
            supportRoot
            .appendingPathComponent(AppInfo.supportDirectoryName, isDirectory: true)
            .appendingPathComponent(AppInfo.databaseFileName)
        return fileManager.fileExists(atPath: legacyDatabase.path)
            && !fileManager.fileExists(atPath: newDatabase.path)
    }

    /// Reads the legacy item only while the current key is missing, so a finished migration
    /// never touches it again.
    private func isKeyCopyPending() throws -> Bool {
        guard try !hasKey(currentKeyStore) else { return false }
        return try hasKey(legacyKeyStore)
    }

    private func hasKey(_ store: KeychainDatabaseKeyStore) throws -> Bool {
        do {
            _ = try store.loadExistingKey()
            return true
        } catch KeyStoreError.missingKey {
            return false
        }
    }
}
