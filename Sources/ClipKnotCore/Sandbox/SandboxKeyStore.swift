import Foundation
import Security

/// Keeps the database key in a file of a throwaway directory instead of the Keychain, so a
/// sandbox run never asks for a password and never touches the real key.
public struct FileDatabaseKeyStore: DatabaseKeyStore {
    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func loadOrCreateKey() throws -> Data {
        if FileManager.default.fileExists(atPath: url.path) {
            let key = try Data(contentsOf: url)
            guard key.count == 32 else { throw KeyStoreError.corruptKey }
            return key
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { throw KeyStoreError.randomGenerationFailed(status) }
        let key = Data(bytes)
        guard
            FileManager.default.createFile(
                atPath: url.path, contents: key, attributes: [.posixPermissions: 0o600])
        else { throw KeyStoreError.missingKey }
        return key
    }
}

/// Parked secrets that live in memory only, for sandbox runs and tests.
public final class InMemorySecretVault: SecretVault, @unchecked Sendable {
    private let lock = NSLock()
    private var secrets: [String: String] = [:]

    public init() {}

    public func store(_ secret: String, key: String) throws {
        lock.withLock {
            secrets[key] = secret
        }
    }

    public func read(key: String) throws -> String? {
        lock.withLock { secrets[key] }
    }

    public func delete(key: String) throws {
        _ = lock.withLock { secrets.removeValue(forKey: key) }
    }

    public func keys() throws -> [String] {
        lock.withLock { Array(secrets.keys).sorted() }
    }
}

/// A login item that is never registered, for sandbox runs.
public struct SandboxLoginItemService: LoginItemService {
    public init() {}

    public var status: LoginItemStatus { .disabled }

    public func setEnabled(_ enabled: Bool) throws {}
}
