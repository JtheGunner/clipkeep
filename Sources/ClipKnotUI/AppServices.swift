import AppKit
import ClipKnotCore

/// What the main window's areas work with once the database is open. An area that needs a shared,
/// stateful instance (one that must not exist twice) adds it here when it is migrated.
public final class AppServices: Sendable {
    public let database: Database
    let templates: TemplatesModel
    let pasteboards: PasteboardsModel
    let snippets: SnippetsModel
    public let notes: NotesAreaModel
    let clipboard: ClipboardModel
    let importer: ImportModel
    let modules: ModuleSwitches
    let transfer: DataTransferModel
    let settings: SettingsModel

    @MainActor
    public init(
        database: Database, clipboard clipboardServices: ClipboardServices = ClipboardServices(),
        importer textImporter: TextImporter? = nil,
        settings settingsServices: SettingsServices = SettingsServices(),
        onCopied: @escaping @MainActor (CopiedItem) -> Void = { _ in }
    ) {
        self.database = database
        templates = TemplatesModel(store: TemplateStore(database: database))
        pasteboards = PasteboardsModel(store: PasteboardStore(database: database))
        snippets = SnippetsModel(store: SnippetStore(database: database))
        notes = NotesAreaModel(store: NoteStore(database: database))
        importer = ImportModel(
            importer: textImporter ?? TextImporter(database: database, secretSink: nil),
            remover: ImportRemover(database: database), retention: settingsServices.retention)
        settings = SettingsModel(services: settingsServices)
        modules = settingsServices.modules
        clipboard = ClipboardModel(database: database, services: clipboardServices)
        clipboard.onExported = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
        clipboard.pasteboardsEnabled = settingsServices.modules.isEnabled(.pasteboards)
        clipboard.notesEnabled = settingsServices.modules.isEnabled(.notes)
        let notesArea = notes
        clipboard.onNoteCreated = { notesArea.reload() }
        clipboard.onCopied = onCopied
        snippets.onCopied = onCopied
        notes.onCopied = onCopied
        let thumbnailSource = clipboard
        pasteboards.thumbnailLoader = {
            await thumbnailSource.thumbnail(contentID: $0, maxPixel: $1)
        }
        let browser = ClipboardBrowser(database: database)
        pasteboards.entityLoader = { (try? browser.entities(contentIDs: $0)) ?? [:] }
        let modules = settingsServices.modules
        let clipboardModel = clipboard
        modules.observe {
            Task { @MainActor in
                clipboardModel.pasteboardsEnabled = modules.isEnabled(.pasteboards)
                clipboardModel.notesEnabled = modules.isEnabled(.notes)
            }
        }
        let secrets = settingsServices.secrets
        transfer = DataTransferModel(
            database: database, retention: settingsServices.retention,
            isException: { secrets?.isException($0) ?? false })
        transfer.onExported = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }
}
