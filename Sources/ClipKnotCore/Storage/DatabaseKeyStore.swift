import Foundation
import Security

public enum KeyStoreError: Error, Equatable {
    case randomGenerationFailed(Int32)
    case keychain(Int32)
    case corruptKey
    case missingKey
}

/// Provides the 32-byte database key. The key never lives in the database directory.
public protocol DatabaseKeyStore: Sendable {
    func loadOrCreateKey() throws -> Data
}

/// Stores the key as a generic password item in the macOS Keychain.
public struct KeychainDatabaseKeyStore: DatabaseKeyStore {
    private let service: String
    private let account: String

    public init(service: String = AppInfo.bundleIdentifier, account: String = "database-key") {
        self.service = service
        self.account = account
    }

    public func loadOrCreateKey() throws -> Data {
        if let key = try load() { return key }
        return try create()
    }

    /// Returns the stored key and never creates one, for read-only tools that must not write to
    /// the Keychain.
    public func loadExistingKey() throws -> Data {
        guard let key = try load() else { throw KeyStoreError.missingKey }
        return key
    }

    /// Whether the item exists. Reads attributes only, never the secret, so macOS shows no
    /// password prompt for it.
    public func keyItemExists() throws -> Bool {
        var query = baseQuery
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw KeyStoreError.keychain(status) }
        return true
    }

    /// Removes the key. Only for tests and a future "reset" feature.
    public func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeyStoreError.keychain(status)
        }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private func load() throws -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeyStoreError.keychain(status) }
        guard let key = result as? Data, key.count == 32 else { throw KeyStoreError.corruptKey }
        return key
    }

    /// Stores an existing key, for the one-time migration from the legacy Keychain service.
    /// Fails when an item already exists, so a present key is never overwritten.
    public func store(_ key: Data) throws {
        guard key.count == 32 else { throw KeyStoreError.corruptKey }
        let status = SecItemAdd(addAttributes(for: key) as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeyStoreError.keychain(status) }
    }

    private func addAttributes(for key: Data) -> [String: Any] {
        var attributes = baseQuery
        attributes[kSecValueData as String] = key
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return attributes
    }

    private func create() throws -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        let randomStatus = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard randomStatus == errSecSuccess else {
            throw KeyStoreError.randomGenerationFailed(randomStatus)
        }
        let key = Data(bytes)

        let status = SecItemAdd(addAttributes(for: key) as CFDictionary, nil)
        if status == errSecDuplicateItem, let existing = try load() {
            // Another process created the key between our lookup and insert; use theirs.
            return existing
        }
        guard status == errSecSuccess else { throw KeyStoreError.keychain(status) }
        return key
    }
}
