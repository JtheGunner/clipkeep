import ClipKnotCore
import Foundation
import Observation
import os

/// The state of the clipboard history area: the entries that pass the filters (day, topic, entity,
/// pasteboard and the search) in one list grouped by day, and one entry with its context and score
/// explanation below.
///
/// Actions on the shown entry (pin, delete, copy, export, secrets, snippets, pasteboards, topics)
/// live in `ClipboardModel+Actions.swift`.
@MainActor @Observable
public final class ClipboardModel {
    nonisolated static let logger = Logger(subsystem: "li.wuermli.clipknot", category: "clipboard")
    /// Entries loaded at once, and loaded again each time the list is scrolled to its end.
    static let entryPageSize = 200
    static let searchLimit = 200

    let browser: ClipboardBrowser
    let search: SearchService
    let actions: ItemActions
    let exporter: MarkdownExporter
    let topics: TopicService
    let pasteboards: PasteboardStore
    let services: ClipboardServices
    let thumbnails: ThumbnailCache

    // MARK: - Filters

    public private(set) var entityChoices: [EntityChoice] = []
    public private(set) var entityFilter: EntityFilter?
    /// The days with a session, newest first (only sessions of the entity filter).
    public private(set) var dayChoices: [DayChoice] = []
    /// Midnight of the chosen day, nil for every day.
    public private(set) var dayFilter: Date?
    public private(set) var pasteboardChoices: [NamedPasteboard] = []
    public private(set) var pasteboardFilterID: Int64?
    /// The topics offered by the topic filter (only those with a session of the entity filter).
    public private(set) var topicFilterChoices: [TopicSummary] = []
    public private(set) var topicFilterID: Int64?

    // MARK: - Entries

    public private(set) var query = ""
    public private(set) var rows: [EntryRow] = []
    public internal(set) var selectedRowID: Int?
    var entriesExhausted = true
    /// How many hits the current search or scope shows; it grows by a page each time the end of
    /// the list is reached.
    var searchRowLimit = ClipboardModel.searchLimit

    // MARK: - Detail

    public internal(set) var detail: EntryDetail?
    /// The session and topic of the shown entry's newest copy.
    private(set) var detailSession: EntryInfo.Session?
    /// The ids behind `detailSession`, for the actions on the session and its topic.
    public private(set) var detailSessionID: Int64?
    public private(set) var detailTopicID: Int64?
    public internal(set) var parkedSecret: ParkedSecret?
    public internal(set) var pasteboardMemberships: Set<Int64> = []
    public internal(set) var lastDeletedID: Int64?
    public internal(set) var isWorkingOnSecret = false
    public internal(set) var isExporting = false
    var baseHeader = ""
    var exportNote = ""
    var secretNote = ""
    var snippetNote = ""
    var noteNote = ""
    var imageNote = ""

    /// Called with the exported file, so the app can show it in the Finder.
    @ObservationIgnored public var onExported: (URL) -> Void = { _ in }

    private var shownChangeToken: String?
    private let calendar: Calendar

    public init(
        database: Database, services: ClipboardServices = ClipboardServices(),
        thumbnails: ThumbnailCache = .shared, calendar: Calendar = .current
    ) {
        self.thumbnails = thumbnails
        // The list, its filters and the polling for changes read on the search connection, so they
        // do not wait for a long write such as maintenance. The detail of a selected entry, also
        // when a reload selects it again, and every action still wait on the writer.
        browser = ClipboardBrowser(database: database, reads: .search)
        search = SearchService(database: database, reads: .search)
        actions = ItemActions(database: database)
        exporter = MarkdownExporter(database: database)
        topics = TopicService(database: database)
        pasteboards = PasteboardStore(database: database, reads: .search)
        self.services = services
        self.calendar = calendar
    }

    // MARK: - Previews

    /// The thumbnail of a stored image. It is made off the main thread and cached, so a list of
    /// images never waits for a decode; nil when the entry holds no readable image.
    public func thumbnail(contentID: Int64, maxPixel: Int) async -> Thumbnail? {
        let load = services.loadImage
        return await thumbnails.thumbnail(contentID: contentID, maxPixel: maxPixel) {
            try load(contentID)?.data
        }
    }

    /// The pixel size of each image whose thumbnail has been made, for the size column.
    public private(set) var imagePixelSizes: [Int64: PixelSize] = [:]

    func setPixelSize(_ size: PixelSize?, for contentID: Int64) {
        if imagePixelSizes[contentID] != size { imagePixelSizes[contentID] = size }
    }

    /// The line under the title of a row: its size, then its marks. An image shows its type until
    /// its pixel size is known, so the row keeps its height.
    public static func detailLine(of row: ClipboardRow, imageSize: PixelSize?) -> String {
        var parts = [sizeLabel(of: row, imageSize: imageSize) ?? row.typeName]
        if row.isPinned { parts.append("angeheftet") }
        if row.isStarred { parts.append("markiert") }
        if row.isSecret { parts.append("Secret") }
        return parts.joined(separator: " · ")
    }

    /// The size of a row; an image shows its pixel size once that is known.
    public static func sizeLabel(of row: ClipboardRow, imageSize: PixelSize?) -> String? {
        imageSize?.label ?? row.sizeLabel
    }

    // MARK: - Derived state

    /// What the header above the entries says: the selection, then the notes of the last actions.
    public var header: String {
        [baseHeader, exportNote, secretNote, snippetNote, noteNote, imageNote].filter {
            !$0.isEmpty
        }
        .joined(separator: "\n")
    }

    /// The rows under day headers, newest day first. A search lists its hits by relevance, which
    /// day headers would break up, so a search shows one group without headers.
    public var groups: [EntryGroup] {
        trimmedQuery.isEmpty
            ? EntryGroup.byDay(rows, calendar: calendar) : EntryGroup.ungrouped(rows)
    }

    /// Whether the Pasteboards module is on. While it is off the pasteboard filter and the
    /// pasteboard actions are hidden, and a chosen pasteboard filter is dropped.
    public var pasteboardsEnabled = true {
        didSet {
            if !pasteboardsEnabled, pasteboardFilterID != nil { setPasteboardFilter(id: nil) }
        }
    }

    /// Whether the Notes module is on. While it is off, "Als Notiz speichern" is hidden.
    public var notesEnabled = true

    /// Called after an entry became a note, so the notes area shows it.
    @ObservationIgnored public var onNoteCreated: () -> Void = {}

    /// Called after an entry was copied.
    @ObservationIgnored public var onCopied: @MainActor (CopiedItem) -> Void = { _ in }

    public var pasteboardFilter: NamedPasteboard? {
        pasteboardChoices.first { $0.id == pasteboardFilterID }
    }

    public var selectedRow: EntryRow? { rows.first { $0.id == selectedRowID } }

    // MARK: - Showing

    /// Starts over: an empty search, fresh lists and a fingerprint to compare changes with. The
    /// filters stay as the user left them, as far as they still exist.
    public func open() {
        query = ""
        lastDeletedID = nil
        // Taken before the lists: a commit while they load then shows up as a change.
        shownChangeToken = try? browser.changeToken()
        reloadChoices()
        updateBaseHeader()
        reloadRows()
    }

    // MARK: - Keeping up with changes

    /// Copies, the "Kein Secret" notification action and other writers change the database while
    /// the area is open; a cheap fingerprint tells when the lists are out of date. Returns
    /// whether the lists were reloaded.
    @discardableResult
    public func refreshIfChanged() -> Bool {
        guard let token = try? browser.changeToken(), token != shownChangeToken else {
            return false
        }
        // Wait while the user is mid-action; the next tick looks again.
        guard !isWorkingOnSecret, !isExporting, query.isEmpty else { return false }
        shownChangeToken = token
        refreshKeepingView()
        return true
    }

    /// Reloads the lists, with as many pages of entries as before, and puts the selection back.
    func refreshKeepingView() {
        let keptContentID = selectedRow?.row.contentID
        // A merged topic is gone from the choices, and the filter on it is dropped there.
        reloadChoices()
        updateBaseHeader()
        reloadRows(keepingPages: true)
        guard let keptContentID else { return }
        // New copies may have pushed the entry past the loaded pages. A deleted entry is not
        // looked for.
        if !rows.contains(where: { $0.row.contentID == keptContentID }),
            isStored(contentID: keptContentID)
        {
            loadMoreEntries()
        }
        reselect(contentID: keptContentID)
    }

    /// Whether the entry exists and is not deleted.
    private func isStored(contentID: Int64) -> Bool {
        do {
            return try !search.hits(ids: [contentID]).isEmpty
        } catch {
            Self.logger.error("Entry lookup failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Highlights the row of the entry again and shows its detail, when the list still has it.
    func reselect(contentID: Int64) {
        guard let kept = rows.first(where: { $0.row.contentID == contentID }) else { return }
        selectedRowID = kept.id
        showDetail(contentID: contentID)
    }

    // MARK: - Choices

    func reloadChoices() {
        do {
            entityChoices = try browser.entityChoices()
        } catch {
            Self.logger.error("Entities failed: \(String(describing: error), privacy: .public)")
            entityChoices = []
        }
        if let current = entityFilter, !entityChoices.contains(where: { $0.filter == current }) {
            entityFilter = nil
        }
        reloadPasteboardChoices()
        reloadTopicFilterChoices()
        reloadDayChoices()
    }

    /// Rebuilds the topic filter choices and keeps the chosen topic if it still exists, for
    /// example not after a merge.
    func reloadTopicFilterChoices() {
        do {
            topicFilterChoices = try browser.topics(limit: Self.searchLimit, entity: entityFilter)
        } catch {
            Self.logger.error("Topic filter failed: \(String(describing: error), privacy: .public)")
            topicFilterChoices = []
        }
        if let id = topicFilterID, !topicFilterChoices.contains(where: { $0.id == id }) {
            topicFilterID = nil
        }
    }

    /// Rebuilds the pasteboard choices and keeps the chosen pasteboard if it still exists.
    func reloadPasteboardChoices() {
        do {
            pasteboardChoices = try pasteboards.list()
        } catch {
            Self.logger.error("Pasteboards failed: \(String(describing: error), privacy: .public)")
            pasteboardChoices = []
        }
        if let id = pasteboardFilterID, !pasteboardChoices.contains(where: { $0.id == id }) {
            pasteboardFilterID = nil
        }
    }

    /// Rebuilds the day choices (every day with a session) and keeps the chosen day if it is still
    /// among them.
    func reloadDayChoices() {
        do {
            dayChoices = try browser.days(entity: entityFilter, calendar: calendar)
        } catch {
            Self.logger.error("Days failed: \(String(describing: error), privacy: .public)")
            dayChoices = []
        }
        if let day = dayFilter, !dayChoices.contains(where: { $0.day == day }) {
            dayFilter = nil
        }
    }

    // MARK: - Filters

    /// Narrows the entries to those copied on this day (midnight, as in `dayChoices`), together
    /// with the topic, the entity and pasteboard filters and the search. Nil shows every day.
    public func setDayFilter(_ day: Date?) {
        guard day != dayFilter else { return }
        dayFilter = day
        filtersChanged()
    }

    /// Narrows the entries to those with this entity, together with the day, the topic, the
    /// pasteboard filter and the search. It also narrows the offered days and topics; a chosen one
    /// that is no longer offered is dropped. Nil shows every entry.
    public func setEntityFilter(_ filter: EntityFilter?) {
        guard filter != entityFilter else { return }
        entityFilter = filter
        reloadTopicFilterChoices()
        reloadDayChoices()
        filtersChanged()
    }

    public func setPasteboardFilter(id: Int64?) {
        pasteboardFilterID = id
        reloadRows()
    }

    /// Narrows the entries to those copied in a session of this topic, together with the day,
    /// the entity and pasteboard filters and the search. The entity filter also narrows the
    /// offered topics.
    public func setTopicFilter(id: Int64?) {
        guard id != topicFilterID else { return }
        topicFilterID = id
        filtersChanged()
    }

    /// A day, topic or entity filter changed: the note of the earlier scope no longer applies.
    private func filtersChanged() {
        exportNote = ""
        updateBaseHeader()
        reloadRows()
    }

    // MARK: - Headers

    /// Rebuilds the line above the list that says what the day and topic filters show.
    func updateBaseHeader() {
        let format = ClipboardFormat(calendar: calendar)
        var lines: [String] = []
        if let day = dayFilter {
            let count = dayChoices.first { $0.day == day }?.sessionCount ?? 0
            lines.append(
                "\(format.dayTitle(day)) · " + (count == 1 ? "1 Session" : "\(count) Sessions"))
        }
        if let topic = topicFilterChoices.first(where: { $0.id == topicFilterID }) {
            let words = topic.keywords.joined(separator: ", ")
            lines.append(
                "\(topic.label) · \(format.topicSubtitle(topic))"
                    + (words.isEmpty ? "" : "\nBegriffe: \(words)"))
        }
        baseHeader = lines.joined(separator: "\n")
    }

    // MARK: - Entries

    public func setQuery(_ text: String) {
        guard text != query else { return }
        query = text
        reloadRows()
    }

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Loads the entries anew and clears the selection. It starts at the first page unless
    /// `keepingPages` asks for as many as are loaded.
    func reloadRows(keepingPages: Bool = false) {
        entriesExhausted = true
        if !keepingPages { searchRowLimit = Self.searchLimit }
        do {
            let hits = try searchHits(limit: searchRowLimit)
            setRows(rows(from: hits))
            entriesExhausted = hits.count < searchRowLimit
        } catch {
            Self.logger.error("Entries failed: \(String(describing: error), privacy: .public)")
            setRows([])
        }
        selectedRowID = nil
        showNoDetail()
    }

    /// The rows of these hits, each with the entity its content mentions.
    private func rows(from hits: [SearchHit]) -> [ClipboardRow] {
        var entities: [Int64: RowEntity] = [:]
        let contentIDs = hits.map(\.contentID)
        do {
            // In blocks: a refresh asks for every loaded page, and a statement takes only so
            // many parameters.
            for start in stride(from: 0, to: contentIDs.count, by: Self.searchLimit) {
                let block = contentIDs[start...].prefix(Self.searchLimit)
                entities.merge(try browser.entities(contentIDs: Array(block))) { first, _ in first }
            }
        } catch {
            Self.logger.error("Entities failed: \(String(describing: error), privacy: .public)")
            entities = [:]
        }
        return hits.map { ClipboardRow(hit: $0).with(entity: entities[$0.contentID]) }
    }

    private func setRows(_ list: [ClipboardRow]) {
        rows = list.enumerated().map { EntryRow(id: $0.offset, row: $0.element) }
    }

    func rowsRemoving(contentID: Int64) {
        setRows(rows.map(\.row).filter { $0.contentID != contentID })
    }

    func replaceRows(_ transform: (EntryRow) -> EntryRow) {
        rows = rows.map(transform)
    }

    private func searchHits(limit: Int) throws -> [SearchHit] {
        var filter =
            dayFilter.map { SearchFilter.copiedOn($0, limit: limit, calendar: calendar) }
            ?? SearchFilter(limit: limit)
        filter.pasteboardID = pasteboardFilterID
        filter.topicID = topicFilterID
        filter.entity = entityFilter
        return try search.search(trimmedQuery, filter: filter)
    }

    /// The next page of entries; the list asks for it when its last row shows. The search is
    /// asked again for one more page of hits, which keeps the rows already shown and their
    /// selection.
    public func loadMoreEntries() {
        guard !entriesExhausted else { return }
        let limit = searchRowLimit + Self.searchLimit
        do {
            let hits = try searchHits(limit: limit)
            searchRowLimit = limit
            entriesExhausted = hits.count < limit
            guard hits.count > rows.count else { return }
            let start = rows.count
            rows += rows(from: Array(hits[start...])).enumerated().map {
                EntryRow(id: start + $0.offset, row: $0.element)
            }
        } catch {
            entriesExhausted = true
            Self.logger.error("More hits failed: \(String(describing: error), privacy: .public)")
        }
    }

    public func selectRow(_ id: Int?) {
        selectedRowID = id
        guard let row = selectedRow else {
            showNoDetail()
            return
        }
        showDetail(contentID: row.row.contentID)
    }

    // MARK: - Detail

    func showNoDetail() {
        detail = nil
        detailSession = nil
        detailSessionID = nil
        detailTopicID = nil
        parkedSecret = nil
        snippetNote = ""
        noteNote = ""
        imageNote = ""
        pasteboardMemberships = []
    }

    func showDetail(contentID: Int64) {
        lastDeletedID = nil
        secretNote = ""
        snippetNote = ""
        noteNote = ""
        imageNote = ""
        do {
            guard let loaded = try browser.detail(contentID: contentID) else {
                showNoDetail()
                return
            }
            detail = loaded
            detailSession = loadSessionInfo(for: loaded)
            parkedSecret =
                loaded.kind == ContentKind.secret.rawValue
                ? try services.secrets?.secret(forContentID: contentID) : nil
        } catch {
            Self.logger.error("Detail failed: \(String(describing: error), privacy: .public)")
            showNoDetail()
            return
        }
        reloadPasteboardMemberships()
    }

    /// The session of the newest copy and its topic, nil when the entry has none or they cannot be read.
    private func loadSessionInfo(for entry: EntryDetail) -> EntryInfo.Session? {
        detailSessionID = nil
        detailTopicID = nil
        guard let sessionID = entry.occurrences.first?.sessionID else { return nil }
        do {
            guard let session = try browser.session(withID: sessionID) else { return nil }
            let topicInfo = try browser.topicInfo(ofSession: sessionID)
            detailSessionID = sessionID
            detailTopicID = topicInfo?.topicID
            let topic = topicInfo.map {
                EntryInfo.topic(label: $0.label, reason: $0.reason, isManual: $0.isLocked)
            }
            return EntryInfo.Session(change: session.explanation, topic: topic)
        } catch {
            Self.logger.error("Session info failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// The structured info under the entry text.
    func info(imageSize: PixelSize?) -> EntryInfo? {
        detail.map { EntryInfo(entry: $0, imageSize: imageSize, session: detailSession) }
    }

    func reloadPasteboardMemberships() {
        guard let detail else {
            pasteboardMemberships = []
            return
        }
        pasteboardMemberships = Set(
            (try? pasteboards.pasteboardIDs(containing: detail.contentID)) ?? [])
    }

    /// What the text area shows when no entry is selected.
    public var emptyDetailText: String { rows.isEmpty ? "Keine Einträge." : "Eintrag auswählen." }

    /// The entry text; an image also shows the text recognised in it, or says that it was kept out.
    public static func displayedText(of entry: EntryDetail) -> String {
        if let imageText = entry.imageText {
            return entry.text + "\n\nText aus Bild:\n" + imageText
        }
        if entry.imageTextWithheld {
            return entry.text
                + "\n\nText aus Bild: nicht gespeichert (enthält vermutlich ein Secret oder passt zu einer Ignorier-Regel)."
        }
        return entry.text
    }
}
