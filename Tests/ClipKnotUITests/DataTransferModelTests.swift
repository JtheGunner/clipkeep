import Foundation
import Testing

@testable import ClipKnotCore
@testable import ClipKnotUI

@MainActor
@Suite struct DataTransferModelTests {
    private func finishedExport(exceedsImportLimit: Bool) throws -> DataTransferModel {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DataTransferModelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = try Database(
            path: directory.appendingPathComponent("db").path, key: Data(repeating: 7, count: 32))
        let model = DataTransferModel(
            database: database, retention: ClipboardRetention(period: .forever))
        model.finishExport(
            .success(
                ExportResult(
                    url: directory.appendingPathComponent("a.clipknot-backup"), entryCount: 2,
                    withheldSecrets: 0, exceedsImportLimit: exceedsImportLimit)))
        return model
    }

    @Test func anExportThatCannotBeImportedAgainWarns() throws {
        let model = try finishedExport(exceedsImportLimit: true)
        #expect(model.noteTone == .warning)
        #expect(!model.noteIsError)
        #expect(
            model.note
                == "Exportiert nach „a.clipknot-backup“ (2 Einträge). Achtung: Die Datei ist zu "
                + "gross, diese Version von ClipKnot kann sie nicht wieder importieren.")
    }

    @Test func anExportWithinTheLimitDoesNotWarn() throws {
        let model = try finishedExport(exceedsImportLimit: false)
        #expect(model.noteTone == .info)
        #expect(model.note == "Exportiert nach „a.clipknot-backup“ (2 Einträge).")
    }

    @Test func theSummaryNamesWhatWasImported() {
        var report = BackupImportReport()
        report.clipboardEntries = 3
        report.notes = 1
        #expect(DataTransferModel.summary(of: report) == "Importiert: 3 Zwischenablage, 1 Notizen.")
    }

    @Test func anImportOfKnownDataSaysSo() {
        #expect(
            DataTransferModel.summary(of: BackupImportReport()).hasPrefix("Nichts importiert"))
    }

    @Test func eachImportErrorHasItsOwnMessage() {
        let notABackup = DataTransferModel.message(for: BackupImportError.notABackup)
        let newer = DataTransferModel.message(for: BackupImportError.newerVersion(9))
        #expect(notABackup.contains("keine ClipKnot-Sicherung"))
        #expect(newer.contains("neueren Version"))
        #expect(notABackup != newer)
    }
}
