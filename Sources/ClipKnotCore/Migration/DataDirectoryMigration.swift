import Foundation

public enum DataDirectoryMigrationError: Error, Equatable {
    case copyFailed(String)
}

/// Copies the database from the legacy support directory into the ClipKnot one on first launch.
/// Nothing under the legacy directory is moved, deleted or modified, and existing ClipKnot data
/// is never overwritten.
public struct DataDirectoryMigration {
    public enum Outcome: Equatable {
        case notNeeded
        case copied
        case alreadyMigrated
    }

    private static let companionSuffixes = ["", "-wal", "-shm"]

    private let supportRoot: URL

    public init(supportRoot: URL) {
        self.supportRoot = supportRoot
    }

    public func run() throws -> Outcome {
        let fileManager = FileManager.default
        let legacyDirectory = supportRoot.appendingPathComponent(
            LegacyNames.supportDirectory, isDirectory: true)
        let newDirectory = supportRoot.appendingPathComponent(
            AppInfo.supportDirectoryName, isDirectory: true)

        let newDatabase = newDirectory.appendingPathComponent(AppInfo.databaseFileName)
        if fileManager.fileExists(atPath: newDatabase.path) {
            return .alreadyMigrated
        }
        let legacyDatabase = legacyDirectory.appendingPathComponent(LegacyNames.databaseFile)
        guard fileManager.fileExists(atPath: legacyDatabase.path) else {
            return .notNeeded
        }

        let stagingDirectory = supportRoot.appendingPathComponent(
            ".\(AppInfo.supportDirectoryName)-migrating-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(
                at: stagingDirectory, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            for suffix in Self.companionSuffixes {
                let source = legacyDirectory.appendingPathComponent(
                    LegacyNames.databaseFile + suffix)
                guard fileManager.fileExists(atPath: source.path) else { continue }
                try fileManager.copyItem(
                    at: source,
                    to: stagingDirectory.appendingPathComponent(AppInfo.databaseFileName + suffix))
            }
            try install(staging: stagingDirectory, at: newDirectory)
        } catch {
            try? fileManager.removeItem(at: stagingDirectory)
            throw DataDirectoryMigrationError.copyFailed(error.localizedDescription)
        }
        return .copied
    }

    /// Renames the staged directory into place. A new directory that already exists but holds no
    /// database (for example one created by an earlier launch) receives the staged files instead,
    /// and nothing already inside it is overwritten.
    private func install(staging: URL, at target: URL) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: target.path) else {
            try fileManager.moveItem(at: staging, to: target)
            return
        }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: target.path)
        var installed: [URL] = []
        do {
            for name in try fileManager.contentsOfDirectory(atPath: staging.path) {
                let destination = target.appendingPathComponent(name)
                try fileManager.moveItem(at: staging.appendingPathComponent(name), to: destination)
                installed.append(destination)
            }
        } catch {
            for url in installed { try? fileManager.removeItem(at: url) }
            throw error
        }
        try fileManager.removeItem(at: staging)
    }
}
