import Foundation

/// Copies the database key from the legacy Keychain service to the current one, so the migrated
/// database stays readable after the rename. The legacy item is left in place.
public struct DatabaseKeyMigration {
    public enum Outcome: Equatable, Sendable {
        case notNeeded
        case copied
        case alreadyPresent
    }

    private let legacy: KeychainDatabaseKeyStore
    private let current: KeychainDatabaseKeyStore

    private let translateLegacyError: (Error) -> Error

    /// `translateLegacyError` is applied only to errors from reading the legacy item.
    public init(
        legacy: KeychainDatabaseKeyStore, current: KeychainDatabaseKeyStore,
        translateLegacyError: @escaping (Error) -> Error = { $0 }
    ) {
        self.legacy = legacy
        self.current = current
        self.translateLegacyError = translateLegacyError
    }

    public func run() throws -> Outcome {
        do {
            _ = try current.loadExistingKey()
            return .alreadyPresent
        } catch KeyStoreError.missingKey {
            // Fall through: only now is the legacy item read, so a finished migration never
            // touches it again.
        }
        let legacyKey: Data
        do {
            legacyKey = try legacy.loadExistingKey()
        } catch KeyStoreError.missingKey {
            return .notNeeded
        } catch {
            throw translateLegacyError(error)
        }
        try current.store(legacyKey)
        return .copied
    }
}
