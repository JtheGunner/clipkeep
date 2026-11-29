import Foundation
import Security

public enum SecretVaultError: Error, Equatable {
    case keychain(Int32)
    case corruptValue
}

/// Safe storage for parked secrets, outside the database.
public protocol SecretVault: Sendable {
    func store(_ secret: String, key: String) throws
    func read(key: String) throws -> String?
    /// Deleting a missing key is not an error.
    func delete(key: String) throws
    func keys() throws -> [String]
}

/// Keeps all parked secrets in one generic password item of the macOS Keychain.
///
/// One item means one access list: macOS asks for the login password at most once and
/// "Always Allow" covers every secret. With an item per secret the transfer to Bitwarden
/// prompted once per secret. The item is read once and then served from memory, so create a
/// single instance per service and share it.
///
/// Earlier versions kept one item per secret under `legacyService`. They are moved into the
/// consolidated item the first time the vault is used and removed afterwards.
///
/// After a rename, `previousService` names the service the app used before. When this vault
/// has no consolidated item yet, the previous one is copied over on first use. The previous
/// item is never changed or deleted. If it exists but cannot be read (access declined, keychain
/// locked), the vault throws and stays unusable until a later read succeeds: it never treats
/// the previous secrets as absent, so nothing creates the new item without them. A failed read
/// is remembered for the rest of the process and rethrown without asking the Keychain again, so
/// a declined prompt is not repeated for every later use; the next start asks once more.
public final class KeychainSecretVault: SecretVault, @unchecked Sendable {
    public static let defaultService = AppInfo.bundleIdentifier + ".parked-secrets"
    private static let account = "all-secrets"

    private let legacyService: String
    private let service: String
    private let previousConsolidatedService: String?
    private let readPreviousItem: ConsolidatedItemReader
    private let lock = NSLock()
    private var cache: [String: String]?
    private var itemExists = false
    private var previousItemFailure: (any Error)?

    /// Returns the data of a service's consolidated item, nil when there is none, and throws for
    /// any other Keychain failure.
    typealias ConsolidatedItemReader = @Sendable (_ service: String) throws -> Data?

    public convenience init(
        service legacyService: String = defaultService, previousService: String? = nil
    ) {
        self.init(
            service: legacyService, previousService: previousService,
            readPreviousItem: Self.readConsolidatedItem)
    }

    /// - Parameter readPreviousItem: reads the previous service's consolidated item; replaced in
    ///   tests to simulate Keychain failures.
    init(
        service legacyService: String, previousService: String?,
        readPreviousItem: @escaping ConsolidatedItemReader
    ) {
        self.legacyService = legacyService
        self.service = legacyService + ".v2"
        self.previousConsolidatedService = previousService.map { $0 + ".v2" }
        self.readPreviousItem = readPreviousItem
    }

    public func store(_ secret: String, key: String) throws {
        try mutate { secrets in
            guard secrets[key] == nil else {
                throw SecretVaultError.keychain(errSecDuplicateItem)
            }
            secrets[key] = secret
        }
    }

    public func read(key: String) throws -> String? {
        try lock.withLock { try loaded()[key] }
    }

    public func delete(key: String) throws {
        try mutate { _ = $0.removeValue(forKey: key) }
    }

    public func keys() throws -> [String] {
        try lock.withLock { Array(try loaded().keys) }
    }

    // MARK: - Consolidated item

    /// Applies `change` to a copy and keeps it only once the Keychain accepted it.
    private func mutate(_ change: (inout [String: String]) throws -> Void) throws {
        try lock.withLock {
            var secrets = try loaded()
            let before = secrets
            try change(&secrets)
            guard secrets != before else { return }
            try save(secrets)
            cache = secrets
        }
    }

    /// The secrets, read from the Keychain on first use. Call with the lock held.
    private func loaded() throws -> [String: String] {
        if let cache { return cache }
        var secrets = try loadConsolidated()
        if !itemExists, let carriedOver = try loadPreviousConsolidated(), !carriedOver.isEmpty {
            try save(carriedOver)
            secrets = carriedOver
        }
        let legacy = migrateLegacy(into: &secrets)
        if !legacy.isEmpty {
            try save(secrets)
            for account in legacy { removeLegacyItem(account) }
        }
        cache = secrets
        return secrets
    }

    private func loadConsolidated() throws -> [String: String] {
        var query = consolidatedQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            itemExists = false
            return [:]
        }
        guard status == errSecSuccess else { throw SecretVaultError.keychain(status) }
        guard let data = result as? Data,
            let secrets = try? JSONDecoder().decode([String: String].self, from: data)
        else { throw SecretVaultError.corruptValue }
        itemExists = true
        return secrets
    }

    /// The consolidated item of the previous service, or nil when there is none. Any other
    /// Keychain failure (access declined, keychain locked, no user interaction allowed) throws,
    /// so `loaded()` caches nothing, no state is derived from a missing item, and the next use
    /// tries again. The failure is remembered, so that "again" means the next start: asking the
    /// Keychain on every use would show the prompt again for every secret.
    private func loadPreviousConsolidated() throws -> [String: String]? {
        guard let previousConsolidatedService else { return nil }
        if let previousItemFailure { throw previousItemFailure }
        let data: Data?
        do {
            data = try readPreviousItem(previousConsolidatedService)
        } catch {
            previousItemFailure = error
            throw error
        }
        guard let data else { return nil }
        // An item that does not decode can never be carried over; it is ignored and left alone,
        // so it does not block the vault forever.
        return try? JSONDecoder().decode([String: String].self, from: data)
    }

    private static func readConsolidatedItem(service: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw SecretVaultError.keychain(status) }
        guard let data = result as? Data else { throw SecretVaultError.corruptValue }
        return data
    }

    private func save(_ secrets: [String: String]) throws {
        let data = try JSONEncoder().encode(secrets)
        let status: OSStatus
        if itemExists {
            status = SecItemUpdate(
                consolidatedQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        } else {
            var attributes = consolidatedQuery
            attributes[kSecValueData as String] = data
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(attributes as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SecretVaultError.keychain(status) }
        itemExists = true
    }

    private var consolidatedQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: Self.account,
        ]
    }

    // MARK: - Migration of per-secret items

    /// Copies the per-secret items into `secrets` and returns the accounts that were copied.
    /// An item that cannot be read (for example the user denied access) stays where it is
    /// and is tried again next time.
    private func migrateLegacy(into secrets: inout [String: String]) -> [String] {
        var migrated: [String] = []
        for account in legacyAccounts() {
            guard let value = readLegacyItem(account) else { continue }
            // A key already present came from the consolidated item and wins.
            if secrets[account] == nil { secrets[account] = value }
            migrated.append(account)
        }
        return migrated
    }

    private func legacyAccounts() -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return []
        }
        let items = result as? [[String: Any]] ?? []
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    private func readLegacyItem(_ account: String) -> String? {
        var query = legacyQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func removeLegacyItem(_ account: String) {
        SecItemDelete(legacyQuery(account) as CFDictionary)
    }

    private func legacyQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: account,
        ]
    }
}
