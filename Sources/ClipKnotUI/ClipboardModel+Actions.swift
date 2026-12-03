import AppKit
import ClipKnotCore
import Foundation

/// Actions on the shown entry and on its session and topic: pin, star, delete, copy, export,
/// secrets, snippets, pasteboards and topics.
extension ClipboardModel {
    // MARK: - Button states

    public var isSecretEntry: Bool { detail?.kind == ContentKind.secret.rawValue }
    public var canCopy: Bool { detail != nil && !isSecretEntry }
    public var hasParkedSecret: Bool { parkedSecret != nil && parkedSecret?.state != .lost }

    /// What an export writes: the filtered day or the filtered topic. With both set, or neither,
    /// there is no single day, session or topic to export.
    var exportScope: ExportScope? {
        switch (dayFilter, topicFilterID) {
        case (let day?, nil): .day(day)
        case (nil, let topic?): .topic(topic)
        default: nil
        }
    }

    public var canExport: Bool { exportScope != nil && !isExporting }

    // MARK: - Pin, star, delete

    public func togglePinned() {
        guard let detail else { return }
        let pinned = !detail.isPinned
        guard run({ try actions.setPinned(pinned, contentID: detail.contentID) }) else { return }
        refreshRows(of: detail.contentID, isPinned: pinned, isStarred: detail.isStarred)
    }

    public func toggleStarred() {
        guard let detail else { return }
        let starred = !detail.isStarred
        guard run({ try actions.setStarred(starred, contentID: detail.contentID) }) else { return }
        refreshRows(of: detail.contentID, isPinned: detail.isPinned, isStarred: starred)
    }

    public func deleteSelected() {
        guard let detail, run({ try actions.delete(contentID: detail.contentID) }) else { return }
        // The entry may stand in the list more than once, one row per copy.
        rowsRemoving(contentID: detail.contentID)
        selectedRowID = nil
        showNoDetail()
        lastDeletedID = detail.contentID
    }

    public func undoDelete() {
        guard let id = lastDeletedID, run({ try actions.restore(contentID: id) }) else { return }
        lastDeletedID = nil
        reloadRows()
    }

    /// Updates the rows and the detail in place, so the list keeps its place.
    private func refreshRows(of contentID: Int64, isPinned: Bool, isStarred: Bool) {
        replaceRows { entry in
            entry.row.contentID == contentID
                ? EntryRow(
                    id: entry.id, row: entry.row.with(isPinned: isPinned, isStarred: isStarred))
                : entry
        }
        showDetail(contentID: contentID)
    }

    func run(_ action: () throws -> Bool) -> Bool {
        do {
            return try action()
        } catch {
            Self.logger.error("Action failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    // MARK: - Copy

    /// Puts the shown entry back on the pasteboard. Returns false when nothing could be written.
    @discardableResult
    public func copySelected() -> Bool {
        guard let detail, !isSecretEntry,
            write(detail.text, contentID: detail.contentID, kind: detail.kind)
        else { return false }
        onCopied(.entry(ContentKind(rawValue: detail.kind)))
        return true
    }

    private func write(_ text: String, contentID: Int64, kind: String) -> Bool {
        guard kind == ContentKind.image.rawValue else {
            // The formatting the text was copied with goes along; without it, the plain text.
            let flavours = (try? services.loadFlavours(contentID)) ?? [:]
            return services.copyWriter.copy(text, flavours: flavours)
        }
        // An image entry's text is only its label: the stored image goes on the pasteboard.
        do {
            guard let image = try services.loadImage(contentID) else { return false }
            return services.copyWriter.copyImage(image)
        } catch {
            return false
        }
    }

    /// Selects the row and copies its entry, as the context menu does; used by a double click.
    /// An ID that is no entry, such as a day header, changes nothing.
    @discardableResult
    public func copyRow(_ id: Int) -> Bool {
        guard rows.contains(where: { $0.id == id }) else { return false }
        if selectedRowID != id { selectRow(id) }
        return copySelected()
    }

    // MARK: - Action state

    /// What the actions need to know about the entry they act on. The detail buttons read it from
    /// the shown entry, the context menu from the clicked row.
    public var detailActionState: EntryActionState {
        guard let detail else { return .none }
        return EntryActionState(
            hasEntry: true, isPinned: detail.isPinned, isStarred: detail.isStarred,
            isImage: detail.kind == ContentKind.image.rawValue, isSecret: isSecretEntry,
            showsSecretActions: hasParkedSecret, memberships: pasteboardMemberships)
    }

    /// The action state of a list row, which need not be the selected one. Nil for an unknown row.
    public func actionState(forRow id: Int) -> EntryActionState? {
        guard let entry = rows.first(where: { $0.id == id }) else { return nil }
        let row = entry.row
        return EntryActionState(
            hasEntry: true, isPinned: row.isPinned, isStarred: row.isStarred,
            isImage: row.preview == .image, isSecret: row.isSecret,
            showsSecretActions: row.isSecret,
            memberships: Set((try? pasteboards.pasteboardIDs(containing: row.contentID)) ?? []))
    }

    // MARK: - Save an image as a file

    public var canSaveImage: Bool { detail?.kind == ContentKind.image.rawValue }

    /// The name the save dialog starts with: "Bild" and the extension of the stored format. Nil
    /// when the shown entry is no image or the image is gone.
    public func suggestedImageFileName() -> String? {
        guard let image = storedImage() else { return nil }
        return "Bild." + image.format.rawValue.lowercased()
    }

    /// Writes the stored image of the shown entry to `url`, unchanged, in the format it was
    /// copied in. Returns false, with a note in the header, when nothing could be written.
    @discardableResult
    public func saveImage(to url: URL) -> Bool {
        guard let image = storedImage() else {
            imageNote =
                "Bild nicht gespeichert: Der Eintrag ist kein Bild oder nicht mehr verfügbar."
            return false
        }
        do {
            try image.data.write(to: url, options: .atomic)
            imageNote = "Bild gespeichert: \(url.lastPathComponent)"
            return true
        } catch {
            Self.logger.error("Image save failed: \(String(describing: error), privacy: .public)")
            imageNote = "Bild nicht gespeichert: \(error.localizedDescription)"
            return false
        }
    }

    private func storedImage() -> PasteboardImage? {
        guard canSaveImage, let detail else { return nil }
        return (try? services.loadImage(detail.contentID)) ?? nil
    }

    // MARK: - Export

    /// Exports the selected day, session or topic into `directory`. The document is built and
    /// written off the main thread; a large export would freeze the window.
    public func export(to directory: URL) {
        guard let scope = exportScope, !isExporting else { return }
        isExporting = true
        exportNote = "Export läuft …"
        let exporter = exporter
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result<(MarkdownDocument, URL)?, Error> {
                    guard let document = try exporter.export(scope) else { return nil }
                    return (document, try MarkdownExporter.write(document, to: directory))
                }
            }.value
            self?.finishExport(result)
        }
    }

    func finishExport(_ result: Result<(MarkdownDocument, URL)?, Error>) {
        isExporting = false
        switch result {
        case .success(nil):
            exportNote = "Nichts zu exportieren."
        case .success(let (document, url)?):
            exportNote =
                "Exportiert: \(url.lastPathComponent) (\(document.entryCount) Einträge"
                + (document.withheldSecrets > 0
                    ? ", \(document.withheldSecrets) Secrets nicht exportiert" : "") + ")"
            onExported(url)
        case .failure(let error):
            Self.logger.error("Export failed: \(String(describing: error), privacy: .public)")
            exportNote = "Export fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    // MARK: - Secrets

    /// Copies the secret behind the shown placeholder to the clipboard, fetching it from
    /// Bitwarden if it no longer sits in the Keychain.
    public func fetchSecret() {
        guard let parked = parkedSecret, !isWorkingOnSecret, let bitwarden = services.bitwarden
        else { return }
        let copyWriter = services.copyWriter
        runSecretAction(working: "Secret wird abgerufen …") {
            let value = try await bitwarden.retrieve(secretID: parked.id)
            copyWriter.copySecret(value)
            return "Secret in die Zwischenablage kopiert (wird nach 60 Sekunden entfernt)."
        }
    }

    /// Turns the placeholder back into a normal entry; the caller has asked before.
    public func markNotSecret() {
        guard let parked = parkedSecret, !isWorkingOnSecret, let bitwarden = services.bitwarden
        else { return }
        let contentID = detail?.contentID
        runSecretAction(working: "Wird zurückgestellt …") {
            try await bitwarden.markNotSecret(id: parked.id)
            return "Als normaler Eintrag gespeichert."
        } then: { [weak self] in
            // The placeholder text changed; reload what is shown.
            self?.reloadRows()
            if let contentID { self?.reselect(contentID: contentID) }
        }
    }

    private func runSecretAction(
        working: String, _ action: @escaping @Sendable () async throws -> String,
        then reload: (@MainActor () -> Void)? = nil
    ) {
        isWorkingOnSecret = true
        secretNote = working
        Task { [weak self] in
            let message: String
            do {
                message = try await action()
            } catch {
                Self.logger.error(
                    "Secret action failed: \(String(describing: error), privacy: .public)")
                message = Self.secretFailureText(error)
            }
            self?.isWorkingOnSecret = false
            reload?()
            self?.secretNote = message
        }
    }

    static func secretFailureText(_ error: Error) -> String {
        if let error = error as? BitwardenError {
            switch error {
            case .locked, .loggedOut:
                return
                    "Bitwarden ist gesperrt: unter Einstellungen > Zwischenablage > Bitwarden entsperren."
            case .notInstalled: return "Bitwarden-CLI („bw“) ist nicht installiert."
            case .offline: return "Keine Verbindung zu Bitwarden."
            case .busy: return "Eine Übertragung läuft gerade, bitte gleich nochmal versuchen."
            default: return "Bitwarden hat nicht geantwortet."
            }
        }
        if error as? ParkingError != nil {
            return "Das Secret ist nicht mehr auffindbar."
        }
        return "Aktion fehlgeschlagen."
    }

    // MARK: - Snippets

    /// Stores the shown entry as a snippet. Returns true when the language is not recognised and
    /// the caller has to ask for one and call again with it. A single entry is small enough to
    /// anonymise on the main thread.
    @discardableResult
    public func saveAsSnippet(language: SnippetLanguage? = nil) -> Bool {
        guard let detail, let promoter = services.promoter else { return false }
        do {
            let outcome = try promoter.promote(contentID: detail.contentID, language: language)
            if outcome == .needsLanguage { return true }
            snippetNote = Self.snippetNoteText(outcome)
        } catch {
            Self.logger.error("Promotion failed: \(String(describing: error), privacy: .public)")
            snippetNote = "Snippet konnte nicht gespeichert werden."
        }
        return false
    }

    static func snippetNoteText(_ outcome: PromotionOutcome) -> String {
        switch outcome {
        case .stored: "Als Snippet gespeichert."
        case .needsLanguage: ""
        case .unavailable: "Der Eintrag ist nicht mehr verfügbar."
        case .tooLarge: "Der Eintrag ist zu gross für ein Snippet."
        case .residualSecret:
            "Nicht gespeichert: der Text enthält nach dem Anonymisieren noch ein mögliches Secret."
        }
    }

    // MARK: - Notes

    /// The note text of an entry as RTF, in the look of a typed note.
    static func noteRTF(from text: String) -> Data? {
        let attributed = NSAttributedString(
            string: text, attributes: NoteTextEditing.baseAttributes)
        return try? attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    /// Stores the shown text entry as a new, closed note and says so in the header. Images and
    /// secret placeholders are refused: they have no text, or none that may be kept in clear.
    /// Returns whether a note was created.
    @discardableResult
    public func saveAsNote() -> Bool {
        guard let detail, let notes = services.notes, notesEnabled, canCopy,
            detail.kind != ContentKind.image.rawValue
        else { return false }
        guard let rtf = Self.noteRTF(from: detail.text) else {
            noteNote = "Notiz konnte nicht gespeichert werden."
            return false
        }
        do {
            let note = try notes.create(color: .yellow, rtf: rtf)
            try notes.setOpen(id: note.id, false)
        } catch NoteError.tooLarge {
            noteNote = "Der Eintrag ist zu gross für eine Notiz."
            return false
        } catch {
            Self.logger.error(
                "Saving a note failed: \(String(describing: error), privacy: .public)")
            noteNote = "Notiz konnte nicht gespeichert werden."
            return false
        }
        noteNote = "Als Notiz gespeichert."
        onNoteCreated()
        return true
    }

    // MARK: - Pasteboards

    /// Adds the shown entry to the pasteboard, or removes it when it is in it.
    public func togglePasteboard(_ board: NamedPasteboard) {
        guard let detail else { return }
        do {
            if pasteboardMemberships.contains(board.id) {
                try pasteboards.remove(contentID: detail.contentID, from: board.id)
            } else {
                try pasteboards.add(contentID: detail.contentID, to: board.id)
            }
        } catch {
            Self.logger.error("Pasteboard failed: \(String(describing: error), privacy: .public)")
        }
        pasteboardChanged()
    }

    /// Creates a pasteboard and adds the shown entry to it. Returns the reason when it fails,
    /// so the sheet can show it.
    public func createPasteboardForSelected(name: String) -> String? {
        guard let detail else { return nil }
        do {
            let board = try pasteboards.create(name: name)
            try pasteboards.add(contentID: detail.contentID, to: board.id)
        } catch PasteboardError.nameTaken {
            return "Ein Pasteboard mit diesem Namen gibt es schon."
        } catch PasteboardError.emptyName {
            return "Der Name darf nicht leer sein."
        } catch {
            Self.logger.error("Pasteboard failed: \(String(describing: error), privacy: .public)")
            return "Das Pasteboard konnte nicht angelegt werden."
        }
        pasteboardChanged()
        return nil
    }

    private func pasteboardChanged() {
        reloadPasteboardChoices()
        reloadPasteboardMemberships()
        if pasteboardFilterID != nil { reloadRows() }
    }

    // MARK: - Topics

    /// The topics a session or topic can move to. Nil, with a note, when there is none or they
    /// cannot be read.
    public func topicChoices(excluding excluded: [Int64]) -> [TopicSummary]? {
        let choices: [TopicSummary]
        do {
            choices = try topics.topics(limit: 200).filter { !excluded.contains($0.id) }
        } catch {
            exportNote = "Themen konnten nicht geladen werden."
            return nil
        }
        guard !choices.isEmpty else {
            exportNote = "Es gibt kein anderes Thema."
            return nil
        }
        return choices
    }

    public func renameTopic(_ id: Int64, to label: String) {
        applyTopicChange { try topics.rename(topic: id, to: label) }
    }

    public func mergeTopic(_ id: Int64, into target: Int64) {
        applyTopicChange { try topics.merge(topic: id, into: target) }
    }

    public func moveSession(_ id: Int64, toTopic target: Int64) {
        applyTopicChange { try topics.assign(sessionID: id, toTopic: target) }
    }

    public func splitSession(_ id: Int64) {
        applyTopicChange { try topics.splitOff(sessionID: id) != nil }
    }

    /// Makes the session of the shown entry a topic of its own.
    public func splitShownSession() {
        guard let id = detailSessionID else {
            exportNote = "Dieser Eintrag gehört zu keiner Session."
            return
        }
        splitSession(id)
    }

    /// The topic of the shown entry's session as the rename dialog needs it. Nil, with a note,
    /// when the entry has no topic.
    public func shownTopic() -> TopicSummary? {
        guard let id = detailTopicID, let topic = try? topics.topic(id: id) else {
            exportNote = "Dieser Eintrag gehört zu keinem Thema."
            return nil
        }
        return topic
    }

    /// Runs a topic change and refreshes the lists; says so when nothing changed.
    private func applyTopicChange(_ change: () throws -> Bool) {
        do {
            let changed = try change()
            exportNote = changed ? "" : "Das Thema gibt es nicht mehr."
            refreshKeepingView()
        } catch {
            Self.logger.error("Topic change failed: \(String(describing: error), privacy: .public)")
            exportNote = "Änderung konnte nicht gespeichert werden."
        }
    }
}
