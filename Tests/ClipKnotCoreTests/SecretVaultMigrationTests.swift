import Foundation
import Security
import Testing

@testable import ClipKnotCore

/// Stands in for the Keychain read of the previous item: fails until `allow()` is called.
private final class DeniedThenAllowedReader: @unchecked Sendable {
    private let lock = NSLock()
    private let data: Data
    private var allowed = false
    private var count = 0

    init(data: Data) { self.data = data }

    var calls: Int { lock.withLock { count } }
    func allow() { lock.withLock { allowed = true } }

    func read(service: String) throws -> Data? {
        try lock.withLock {
            count += 1
            guard allowed else { throw SecretVaultError.keychain(errSecAuthFailed) }
            return data
        }
    }
}

@Suite struct SecretVaultMigrationTests {
    private static func uniqueService() -> String {
        "li.wuermli.clipknot.tests.\(UUID().uuidString)"
    }

    /// Removes every item a test left behind, including the consolidated one.
    private static func cleanUp(_ services: String...) {
        for service in services {
            for name in [service, service + ".v2"] {
                SecItemDelete(
                    [
                        kSecClass as String: kSecClassGenericPassword,
                        kSecAttrService as String: name,
                    ] as CFDictionary)
            }
        }
    }

    private static func addConsolidatedItem(service: String, data: Data) throws {
        let status = SecItemAdd(
            [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service + ".v2",
                kSecAttrAccount as String: "all-secrets",
                kSecValueData as String: data,
            ] as CFDictionary, nil)
        try #require(status == errSecSuccess)
    }

    private static func consolidatedItemExists(service: String) -> Bool {
        SecItemCopyMatching(
            [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service + ".v2",
                kSecAttrAccount as String: "all-secrets",
            ] as CFDictionary, nil) == errSecSuccess
    }

    @Test func copiesThePreviousServicesSecretsAndLeavesThemInPlace() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        let old = KeychainSecretVault(service: previous)
        try old.store("one", key: "a")
        try old.store("two", key: "b")

        let vault = KeychainSecretVault(service: current, previousService: previous)

        #expect(try vault.keys().sorted() == ["a", "b"])
        #expect(try vault.read(key: "a") == "one")
        #expect(try vault.read(key: "b") == "two")
        let untouched = KeychainSecretVault(service: previous)
        #expect(try untouched.keys().sorted() == ["a", "b"])
        #expect(try untouched.read(key: "a") == "one")
    }

    @Test func existingSecretsWinAndNothingIsMerged() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        try KeychainSecretVault(service: previous).store("old", key: "a")
        try KeychainSecretVault(service: previous).store("old too", key: "x")
        try KeychainSecretVault(service: current).store("new", key: "b")

        let vault = KeychainSecretVault(service: current, previousService: previous)

        #expect(try vault.keys() == ["b"])
        #expect(try vault.read(key: "b") == "new")
        #expect(try vault.read(key: "a") == nil)
    }

    @Test func withoutAPreviousServiceNothingIsCopied() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        try KeychainSecretVault(service: previous).store("old", key: "a")

        let vault = KeychainSecretVault(service: current)

        #expect(try vault.keys().isEmpty)
        #expect(!Self.consolidatedItemExists(service: current))
    }

    @Test func theCopyDoesNotNeedThePreviousItemAfterwards() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        try KeychainSecretVault(service: previous).store("one", key: "a")
        _ = try KeychainSecretVault(service: current, previousService: previous).keys()

        Self.cleanUp(previous)

        let restarted = KeychainSecretVault(service: current, previousService: previous)
        #expect(try restarted.read(key: "a") == "one")
        #expect(try restarted.keys() == ["a"])
    }

    @Test func aMissingPreviousItemLeavesTheVaultEmptyAndCreatesNoItem() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }

        let vault = KeychainSecretVault(service: current, previousService: previous)

        #expect(try vault.keys().isEmpty)
        #expect(!Self.consolidatedItemExists(service: current))
    }

    @Test func anUndecodablePreviousItemIsIgnoredAndLeftAlone() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        try Self.addConsolidatedItem(service: previous, data: Data("not json".utf8))

        let vault = KeychainSecretVault(service: current, previousService: previous)

        #expect(try vault.keys().isEmpty)
        #expect(!Self.consolidatedItemExists(service: current))
        #expect(Self.consolidatedItemExists(service: previous))
    }

    @Test func copiedSecretsAreWritableAfterwards() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        try KeychainSecretVault(service: previous).store("one", key: "a")

        let vault = KeychainSecretVault(service: current, previousService: previous)
        try vault.store("two", key: "b")

        let restarted = KeychainSecretVault(service: current)
        #expect(try restarted.keys().sorted() == ["a", "b"])
    }

    @Test func aFailedReadOfThePreviousItemThrowsAndCreatesNothing() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        let reader = DeniedThenAllowedReader(data: try JSONEncoder().encode(["a": "one"]))
        let vault = KeychainSecretVault(
            service: current, previousService: previous, readPreviousItem: reader.read)

        #expect(throws: SecretVaultError.keychain(errSecAuthFailed)) { try vault.keys() }
        #expect(throws: SecretVaultError.keychain(errSecAuthFailed)) {
            try vault.read(key: "a")
        }
        #expect(throws: SecretVaultError.keychain(errSecAuthFailed)) {
            try vault.store("new", key: "b")
        }
        #expect(throws: SecretVaultError.keychain(errSecAuthFailed)) {
            try vault.delete(key: "a")
        }
        #expect(!Self.consolidatedItemExists(service: current))
    }

    @Test func aDeclinedReadIsNotRepeatedAndCreatesNothing() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        let reader = DeniedThenAllowedReader(data: try JSONEncoder().encode(["a": "one"]))
        let vault = KeychainSecretVault(
            service: current, previousService: previous, readPreviousItem: reader.read)

        #expect(throws: SecretVaultError.keychain(errSecAuthFailed)) { try vault.keys() }
        reader.allow()
        #expect(throws: SecretVaultError.keychain(errSecAuthFailed)) { try vault.keys() }
        #expect(throws: SecretVaultError.keychain(errSecAuthFailed)) {
            try vault.store("new", key: "b")
        }

        #expect(reader.calls == 1)
        #expect(!Self.consolidatedItemExists(service: current))
    }

    @Test func aDeclinedReadIsAskedAgainOnTheNextStartAndCarriesTheSecretsOver() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        let reader = DeniedThenAllowedReader(data: try JSONEncoder().encode(["a": "one"]))
        let vault = KeychainSecretVault(
            service: current, previousService: previous, readPreviousItem: reader.read)
        #expect(throws: SecretVaultError.self) { try vault.keys() }

        reader.allow()
        let restarted = KeychainSecretVault(
            service: current, previousService: previous, readPreviousItem: reader.read)

        #expect(try restarted.keys() == ["a"])
        #expect(try restarted.read(key: "a") == "one")
        #expect(reader.calls == 2)
        #expect(try KeychainSecretVault(service: current).keys() == ["a"])
    }

    @Test func anEmptyPreviousItemCreatesNoItem() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        try Self.addConsolidatedItem(
            service: previous, data: try JSONEncoder().encode([String: String]()))

        let vault = KeychainSecretVault(service: current, previousService: previous)

        #expect(try vault.keys().isEmpty)
        #expect(!Self.consolidatedItemExists(service: current))
    }

    @Test func anEmptyNewItemStillCountsAsMigratedAndCopiesNothing() throws {
        let previous = Self.uniqueService()
        let current = Self.uniqueService()
        defer { Self.cleanUp(previous, current) }
        try KeychainSecretVault(service: previous).store("old", key: "a")
        try Self.addConsolidatedItem(
            service: current, data: try JSONEncoder().encode([String: String]()))

        let vault = KeychainSecretVault(service: current, previousService: previous)

        #expect(try vault.keys().isEmpty)
        #expect(try vault.read(key: "a") == nil)
    }
}
