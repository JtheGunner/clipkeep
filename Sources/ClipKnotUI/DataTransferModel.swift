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
    private let retention: ClipboardRetention
    /// The backup read for an import that waits for the user.
    private var pendingDocument: ExportDocument?
    /// The running backup import; tests wait for it.
    var currentTask: Task<Void, Never>?

    /// True while a run is under way, also while an import waits for the user.
    public private(set) var isWorking = false
    /// Set while a backup import waits for `confirmExpiringImport()`.
    public private(set) var retentionPrompt: ImportRetentionPrompt?
    /// What the last run did, or why it failed; empty before the first run.
    public private(set) var note = ""
    /// How `note` is shown.
    private(set) var noteTone = AreaTone.info
    public var noteIsError: Bool { noteTone == .failure }
    /// Called with the written file or folder after a successful export.
    public var onExported: (URL) -> Void = { _ in }

    /// - Parameter isException: whether the user declared a text "not a secret"; such a text is
    ///   exported and imported although the detector flags it.
    public init(
        database: Database, retention: ClipboardRetention,
        isException: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        exporter = DataExporter(database: database, isException: isException)
        importer = BackupImporter(database: database, isException: isException)
        self.retention = retention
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

    /// Imports a backup file, merging it into the stored data. With a retention period, entries
    /// older than it are counted once the file is read; if there are any, nothing is written
    /// until `confirmExpiringImport()`.
    public func importBackup(_ url: URL) {
        guard !isWorking else { return }
        begin("Import läuft …")
        currentTask = Task { [weak self] in
            let read = await Task.detached(priority: .userInitiated) {
                Result { try BackupImporter.read(url) }
            }.value
            switch read {
            case .success(let document): await self?.checkRetention(of: document)
            case .failure(let error): self?.finishImport(.failure(error))
            }
        }
    }

    public func confirmExpiringImport() {
        guard retentionPrompt != nil, let document = pendingDocument else { return }
        retentionPrompt = nil
        pendingDocument = nil
        begin("Import läuft …")
        currentTask = Task { [weak self] in await self?.write(document) }
    }

    /// Drops the read backup without importing it.
    public func cancelExpiringImport() {
        guard retentionPrompt != nil else { return }
        retentionPrompt = nil
        pendingDocument = nil
        isWorking = false
        note = "Import abgebrochen. Nichts wurde importiert."
    }

    private func checkRetention(of document: ExportDocument) async {
        let period = retention.period
        guard let days = period.days else { return await write(document) }
        let importer = importer
        let now = Date()
        let result = await Task.detached(priority: .userInitiated) {
            Result { try importer.expiringCount(of: document, olderThanDays: days, now: now) }
        }.value
        switch result {
        case .success(0):
            await write(document)
        case .success(let affected):
            pendingDocument = document
            retentionPrompt = ImportRetentionPrompt(period: period, affected: affected)
            note = "Der Import wartet auf deine Bestätigung."
        case .failure(let error):
            Self.logger.error(
                "Counting expiring entries failed: \(String(describing: error), privacy: .public)")
            isWorking = false
            note = ImportRetentionPrompt.countFailedMessage
            noteTone = .failure
        }
    }

    private func write(_ document: ExportDocument) async {
        let importer = importer
        let result = await Task.detached(priority: .userInitiated) {
            Result { try importer.run(document) }
        }.value
        finishImport(result)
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
            if exported.exceedsImportLimit {
                note +=
                    " Achtung: Die Datei ist zu gross, diese Version von ClipKnot kann sie "
                    + "nicht wieder importieren."
            }
            noteTone = exported.exceedsImportLimit ? .warning : .info
            onExported(exported.url)
        case .failure(let error):
            Self.logger.error("Export failed: \(String(describing: error), privacy: .public)")
            note = "Export fehlgeschlagen: \(error.localizedDescription)"
            noteTone = .failure
        }
    }

    func finishImport(_ result: Result<BackupImportReport, Error>) {
        isWorking = false
        switch result {
        case .success(let report):
            note = Self.summary(of: report)
            noteTone = .info
        case .failure(let error):
            Self.logger.error(
                "Backup import failed: \(String(describing: error), privacy: .public)")
            note = Self.message(for: error)
            noteTone = .failure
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
        noteTone = .info
    }
}
