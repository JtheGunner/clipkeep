import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct DataDirectoryMigrationTests {
    private let fileManager = FileManager.default
    private let companions = ["", "-wal", "-shm"]

    private func makeSupportRoot() throws -> URL {
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("data-dir-migration-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func legacyDirectory(in root: URL) -> URL {
        root.appendingPathComponent(LegacyNames.supportDirectory, isDirectory: true)
    }

    private func newDirectory(in root: URL) -> URL {
        root.appendingPathComponent(AppInfo.supportDirectoryName, isDirectory: true)
    }

    private func legacyFile(_ suffix: String, in root: URL) -> URL {
        legacyDirectory(in: root).appendingPathComponent(LegacyNames.databaseFile + suffix)
    }

    private func newFile(_ suffix: String, in root: URL) -> URL {
        newDirectory(in: root).appendingPathComponent(AppInfo.databaseFileName + suffix)
    }

    private func writeLegacy(_ suffixes: [String], in root: URL) throws {
        try fileManager.createDirectory(
            at: legacyDirectory(in: root), withIntermediateDirectories: true)
        for suffix in suffixes {
            try Data("legacy\(suffix)".utf8).write(to: legacyFile(suffix, in: root))
        }
    }

    private func contents(of directory: URL) -> [String] {
        (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
    }

    @Test func namesMatchTheDocumentedValues() {
        #expect(LegacyNames.supportDirectory == "Clipkeep")
        #expect(LegacyNames.databaseFile == "clipkeep.db")
        #expect(LegacyNames.bundleIdentifier == "li.wuermli.clipkeep")
        #expect(AppInfo.supportDirectoryName == "ClipKnot")
        #expect(AppInfo.databaseFileName == "clipknot.db")
    }

    @Test func copiesDatabaseAndCompanionsAndKeepsTheOldOnes() throws {
        let root = try makeSupportRoot()
        defer { try? fileManager.removeItem(at: root) }
        try writeLegacy(companions, in: root)

        let outcome = try DataDirectoryMigration(supportRoot: root).run()

        #expect(outcome == .copied)
        for suffix in companions {
            #expect(
                try Data(contentsOf: newFile(suffix, in: root))
                    == Data("legacy\(suffix)".utf8))
            #expect(fileManager.fileExists(atPath: legacyFile(suffix, in: root).path))
        }
        let attributes = try fileManager.attributesOfItem(atPath: newDirectory(in: root).path)
        #expect((attributes[.posixPermissions] as? Int) == 0o700)
        #expect(
            contents(of: root).sorted()
                == [AppInfo.supportDirectoryName, LegacyNames.supportDirectory].sorted())
    }

    @Test func doesNothingWithoutOldDirectory() throws {
        let root = try makeSupportRoot()
        defer { try? fileManager.removeItem(at: root) }

        let outcome = try DataDirectoryMigration(supportRoot: root).run()

        #expect(outcome == .notNeeded)
        #expect(contents(of: root).isEmpty)
    }

    @Test func leavesExistingNewDatabaseUntouched() throws {
        let root = try makeSupportRoot()
        defer { try? fileManager.removeItem(at: root) }
        try writeLegacy([""], in: root)
        try fileManager.createDirectory(
            at: newDirectory(in: root), withIntermediateDirectories: true)
        try Data("new data".utf8).write(to: newFile("", in: root))

        let outcome = try DataDirectoryMigration(supportRoot: root).run()

        #expect(outcome == .alreadyMigrated)
        #expect(try Data(contentsOf: newFile("", in: root)) == Data("new data".utf8))
    }

    @Test func copiesDatabaseWithoutWalFiles() throws {
        let root = try makeSupportRoot()
        defer { try? fileManager.removeItem(at: root) }
        try writeLegacy([""], in: root)

        let outcome = try DataDirectoryMigration(supportRoot: root).run()

        #expect(outcome == .copied)
        #expect(fileManager.fileExists(atPath: newFile("", in: root).path))
        #expect(!fileManager.fileExists(atPath: newFile("-wal", in: root).path))
        #expect(!fileManager.fileExists(atPath: newFile("-shm", in: root).path))
    }

    @Test func failedCopyThrowsAndLeavesNothingBehind() throws {
        let root = try makeSupportRoot()
        try writeLegacy(companions, in: root)
        try fileManager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        defer {
            try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? fileManager.removeItem(at: root)
        }

        do {
            _ = try DataDirectoryMigration(supportRoot: root).run()
            Issue.record("expected the migration to fail")
        } catch let error as DataDirectoryMigrationError {
            guard case .copyFailed(let message) = error else {
                Issue.record("unexpected error \(error)")
                return
            }
            #expect(!message.isEmpty)
        }

        #expect(!fileManager.fileExists(atPath: newDirectory(in: root).path))
        #expect(contents(of: root) == [LegacyNames.supportDirectory])
    }

    @Test func secondRunChangesNothing() throws {
        let root = try makeSupportRoot()
        defer { try? fileManager.removeItem(at: root) }
        try writeLegacy(companions, in: root)
        let migration = DataDirectoryMigration(supportRoot: root)

        #expect(try migration.run() == .copied)
        #expect(try migration.run() == .alreadyMigrated)
        #expect(try Data(contentsOf: newFile("", in: root)) == Data("legacy".utf8))
    }

    @Test func fillsAnExistingNewDirectoryWithoutOverwritingItsFiles() throws {
        let root = try makeSupportRoot()
        defer { try? fileManager.removeItem(at: root) }
        try writeLegacy([""], in: root)
        try fileManager.createDirectory(
            at: newDirectory(in: root), withIntermediateDirectories: true)
        let other = newDirectory(in: root).appendingPathComponent("other.txt")
        try Data("keep".utf8).write(to: other)

        let outcome = try DataDirectoryMigration(supportRoot: root).run()

        #expect(outcome == .copied)
        #expect(try Data(contentsOf: other) == Data("keep".utf8))
        #expect(try Data(contentsOf: newFile("", in: root)) == Data("legacy".utf8))
        #expect(
            contents(of: root).sorted()
                == [AppInfo.supportDirectoryName, LegacyNames.supportDirectory].sorted())
    }

    @Test func failedInstallIntoExistingDirectoryRollsBackAndKeepsExistingFiles() throws {
        let root = try makeSupportRoot()
        defer { try? fileManager.removeItem(at: root) }
        try writeLegacy(companions, in: root)
        try fileManager.createDirectory(
            at: newDirectory(in: root), withIntermediateDirectories: true)
        let existing = newFile("-wal", in: root)
        try Data("pre-existing".utf8).write(to: existing)

        #expect(throws: DataDirectoryMigrationError.self) {
            try DataDirectoryMigration(supportRoot: root).run()
        }

        #expect(!fileManager.fileExists(atPath: newFile("", in: root).path))
        #expect(try Data(contentsOf: existing) == Data("pre-existing".utf8))
        #expect(
            contents(of: root).sorted()
                == [AppInfo.supportDirectoryName, LegacyNames.supportDirectory].sorted())
        #expect(contents(of: newDirectory(in: root)) == [AppInfo.databaseFileName + "-wal"])
    }

    private struct ValidationRejected: Error, Equatable {}

    @Test func rejectedStagedDatabaseIsNotInstalledAndTheErrorPassesThrough() throws {
        let root = try makeSupportRoot()
        defer { try? fileManager.removeItem(at: root) }
        try writeLegacy(companions, in: root)

        #expect(throws: ValidationRejected()) {
            try DataDirectoryMigration(supportRoot: root).run(validatingStagedDatabase: { _ in
                throw ValidationRejected()
            })
        }

        #expect(!fileManager.fileExists(atPath: newDirectory(in: root).path))
        #expect(contents(of: root) == [LegacyNames.supportDirectory])
        for suffix in companions {
            #expect(
                try Data(contentsOf: legacyFile(suffix, in: root))
                    == Data("legacy\(suffix)".utf8))
        }
    }

    @Test func validationSeesTheStagedCopyBeforeItIsInstalled() throws {
        let root = try makeSupportRoot()
        defer { try? fileManager.removeItem(at: root) }
        try writeLegacy(companions, in: root)
        let target = newFile("", in: root)
        var seen: [(name: String, bytes: Data, targetExisted: Bool)] = []

        let outcome = try DataDirectoryMigration(supportRoot: root).run(
            validatingStagedDatabase: { staged in
                let bytes = try Data(contentsOf: staged)
                seen.append(
                    (
                        staged.lastPathComponent, bytes,
                        FileManager.default.fileExists(atPath: target.path)
                    ))
            })

        #expect(outcome == .copied)
        #expect(seen.count == 1)
        #expect(seen.first?.name == AppInfo.databaseFileName)
        #expect(seen.first?.bytes == Data("legacy".utf8))
        #expect(seen.first?.targetExisted == false)
        #expect(try Data(contentsOf: target) == Data("legacy".utf8))
    }
}
