import Foundation

/// A throwaway run of the app: its own data directory, no Keychain, demo data. It is switched on
/// by an environment variable that only a developer sets; a normal launch never has it.
public struct Sandbox: Equatable, Sendable {
    public static let environmentKey = "CLIPKNOT_SANDBOX_DIR"

    public let directory: URL

    /// The sandbox named by the environment, or nil for a normal launch. A relative or empty path
    /// is ignored: a typo must never move the data to an unexpected place.
    public init?(environment: [String: String]) {
        guard let path = environment[Self.environmentKey], path.hasPrefix("/") else {
            return nil
        }
        directory = URL(fileURLWithPath: path, isDirectory: true)
    }

    public var keyFile: URL { directory.appendingPathComponent("database.key") }
    public var databaseFile: URL {
        directory.appendingPathComponent(AppInfo.databaseFileName)
    }

    /// Opens the sandbox database, creating the directory and filling it with demo data the first
    /// time. A later start finds the data again, so a run can be repeated.
    public func openDatabase() throws -> Database {
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        let isNew = !FileManager.default.fileExists(atPath: databaseFile.path)
        let database = try Database(
            path: databaseFile.path,
            key: try FileDatabaseKeyStore(url: keyFile).loadOrCreateKey())
        try Schema.migrator.migrate(database)
        if isNew { try DemoData.seed(database) }
        return database
    }
}
