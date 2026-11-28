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

    /// `validatingStagedDatabase` receives the staged copy of the database before it is
    /// installed. When it throws, nothing is installed, the staging directory is removed and its
    /// error is rethrown unchanged.
    public func run(validatingStagedDatabase validate: ((URL) throws -> Void)? = nil) throws
        -> Outcome
    {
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
        } catch {
            throw discard(stagingDirectory, after: error)
        }
        do {
            try validate?(stagingDirectory.appendingPathComponent(AppInfo.databaseFileName))
        } catch {
            try? fileManager.removeItem(at: stagingDirectory)
            throw error
        }
        do {
            try install(staging: stagingDirectory, at: newDirectory)
        } catch {
            throw discard(stagingDirectory, after: error)
        }
        return .copied
    }

    /// Removes the staging directory and returns the error to throw for a failed copy or install.
    private func discard(_ stagingDirectory: URL, after error: Error) -> Error {
        try? FileManager.default.removeItem(at: stagingDirectory)
        if let migrationError = error as? DataDirectoryMigrationError {
            return migrationError
        }
        return DataDirectoryMigrationError.copyFailed(error.localizedDescription)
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
        // The main database file is the "done" marker, so it is installed last and, on rollback,
        // removed first. A crash can then never leave a database without its companions.
        var installed: [URL] = []
        do {
            for suffix in Self.companionSuffixes.reversed() {
                let name = AppInfo.databaseFileName + suffix
                let source = staging.appendingPathComponent(name)
                guard fileManager.fileExists(atPath: source.path) else { continue }
                let destination = target.appendingPathComponent(name)
                try fileManager.moveItem(at: source, to: destination)
                installed.append(destination)
            }
        } catch {
            try rollBack(installed, after: error)
        }
        try fileManager.removeItem(at: staging)
    }

    /// Removes the already installed files, main database file first. A failure to remove it is
    /// reported, because a lone database file would be mistaken for a finished migration.
    private func rollBack(_ installed: [URL], after cause: Error) throws -> Never {
        let fileManager = FileManager.default
        var removalFailure: Error?
        for url in installed.reversed() {
            do {
                try fileManager.removeItem(at: url)
            } catch {
                if url.lastPathComponent == AppInfo.databaseFileName { removalFailure = error }
            }
        }
        if let removalFailure {
            throw DataDirectoryMigrationError.copyFailed(
                "\(cause.localizedDescription); rollback could not remove "
                    + "\(AppInfo.databaseFileName): \(removalFailure.localizedDescription)")
        }
        throw cause
    }
}
