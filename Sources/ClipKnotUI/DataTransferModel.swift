import ClipKnotCore
import Foundation
import Observation
import os

/// The state of the export of all data and of the import of a backup. Both run off the main
/// thread: a large clipboard would freeze the window.
@MainActor @Observable
public final class DataTransferModel {
    nonisolated static let logger = Logger(subsystem: "li.wuermli.clipknot", category: "transfer")

    private let exporter: DataExporter
    private let importer: BackupImporter

    public private(set) var isWorking = false
    /// What the last run did, or why it failed; empty before the first run.
    public private(set) var note = ""
    public private(set) var noteIsError = false
    /// Called with the written file or folder after a successful export.
    public var onExported: (URL) -> Void = { _ in }

    /// - Parameter isException: whether the user declared a text "not a secret"; such a text is
    ///   exported and imported although the detector flags it.
    public init(
        database: Database, isException: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        exporter = DataExporter(database: database, isException: isException)
        importer = BackupImporter(database: database, isException: isException)
    }

    /// Exports all data in `variant` into `directory`.
    public func export(_ variant: ExportVariant, to directory: URL) {
        guard !isWorking else { return }
        begin("Export läuft …")
        let exporter = exporter
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try exporter.export(variant, to: directory) }
            }.value
            self?.finishExport(result)
        }
    }

    /// Imports a backup file, merging it into the stored data.
    public func importBackup(_ url: URL) {
        guard !isWorking else { return }
        begin("Import läuft …")
        let importer = importer
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try importer.run(BackupImporter.read(url)) }
            }.value
            self?.finishImport(result)
        }
    }

    func finishExport(_ result: Result<ExportResult, Error>) {
        isWorking = false
        switch result {
        case .success(let exported):
            let withheld =
                exported.withheldSecrets > 0
                ? ", \(exported.withheldSecrets) Secrets nicht exportiert" : ""
            note =
                "Exportiert nach „\(exported.url.lastPathComponent)“ (\(exported.entryCount) Einträge\(withheld))."
            noteIsError = false
            onExported(exported.url)
        case .failure(let error):
            Self.logger.error("Export failed: \(String(describing: error), privacy: .public)")
            note = "Export fehlgeschlagen: \(error.localizedDescription)"
            noteIsError = true
        }
    }

    func finishImport(_ result: Result<BackupImportReport, Error>) {
        isWorking = false
        switch result {
        case .success(let report):
            note = Self.summary(of: report)
            noteIsError = false
        case .failure(let error):
            Self.logger.error(
                "Backup import failed: \(String(describing: error), privacy: .public)")
            note = Self.message(for: error)
            noteIsError = true
        }
    }

    static func summary(of report: BackupImportReport) -> String {
        guard report.total > 0 else {
            return "Nichts importiert: Alles aus der Sicherung ist schon vorhanden."
        }
        let parts = [
            (report.clipboardEntries, "Zwischenablage"), (report.snippets, "Snippets"),
            (report.notes, "Notizen"), (report.pasteboards, "Pasteboards"),
            (report.templates, "Templates"),
        ]
        .filter { $0.0 > 0 }
        .map { "\($0.0) \($0.1)" }
        return "Importiert: " + parts.joined(separator: ", ") + "."
    }

    static func message(for error: Error) -> String {
        switch error as? BackupImportError {
        case .notABackup:
            "Das ist keine ClipKnot-Sicherung. Nur die Variante «Sicherung» lässt sich importieren."
        case .newerVersion:
            "Die Sicherung stammt aus einer neueren Version von ClipKnot."
        case .tooLarge:
            "Die Sicherung ist zu gross."
        case nil:
            "Import fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    private func begin(_ message: String) {
        isWorking = true
        note = message
        noteIsError = false
    }
}
