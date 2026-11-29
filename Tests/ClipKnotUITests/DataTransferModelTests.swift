import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct DataTransferModelTests {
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
