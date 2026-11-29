import ClipKnotCore
import Foundation
import Observation
import os

/// The state of the clipboard history area: sessions by day or by topic in the sidebar, the entries of the
/// selection in the list, one entry with its context and score explanation below. The search
/// looks in whatever is selected, or everywhere when nothing is.
///
/// Actions on the shown entry (pin, delete, copy, export, secrets, snippets, pasteboards, topics)
/// live in `ClipboardModel+Actions.swift`.
@MainActor @Observable
public final class ClipboardModel {
    nonisolated static let logger = Logger(subsystem: "li.wuermli.clipknot", category: "clipboard")
    static let sessionPageSize = 50
    static let topicPageSize = 100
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

    // MARK: - Sidebar

    public private(set) var mode = ClipboardMode.days
    public private(set) var entityChoices: [EntityChoice] = []
    public private(set) var entityFilter: EntityFilter?
    public private(set) var selectedItem = SidebarItem.all
    public private(set) var collapsedDays: Set<Date> = []
    public private(set) var expandedTopics: Set<Int64> = []

    var timeline = DayTimeline()
    var daysExhausted = false
    var topicList: [TopicSummary] = []
    var topicLimit = ClipboardModel.topicPageSize
    var topicSessions: [Int64: [SessionSummary]] = [:]

    // MARK: - Entries

    public private(set) var pasteboardChoices: [NamedPasteboard] = []
    public private(set) var pasteboardFilterID: Int64?
    /// The topics offered by the topic filter (only those with a session of the entity filter).
    public private(set) var topicFilterChoices: [TopicSummary] = []
    public private(set) var topicFilterID: Int64?
    public private(set) var query = ""
    public private(set) var rows: [EntryRow] = []
    public internal(set) var selectedRowID: Int?
    var entryCursor: SessionEntry?
    var entriesExhausted = true
    /// How many hits the current search or scope shows; it grows by a page each time the end of
    /// the list is reached.
    var searchRowLimit = ClipboardModel.searchLimit

    // MARK: - Detail

    public internal(set) var detail: EntryDetail?
    public internal(set) var parkedSecret: ParkedSecret?
    public internal(set) var pasteboardMemberships: Set<Int64> = []
    public internal(set) var lastDeletedID: Int64?
    public internal(set) var isWorkingOnSecret = false
    public internal(set) var isExporting = false
    var baseHeader = ""
    var exportNote = ""
    var secretNote = ""
    var snippetNote = ""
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
        browser = ClipboardBrowser(database: database)
        search = SearchService(database: database)
        actions = ItemActions(database: database)
        exporter = MarkdownExporter(database: database)
        topics = TopicService(database: database)
        pasteboards = PasteboardStore(database: database)
        self.services = services
        self.calendar = calendar
        timeline = DayTimeline(calendar: calendar)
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

    /// The subtitle of a row; an image adds its pixel size once that is known.
    public static func subtitle(of row: ClipboardRow, imageSize: PixelSize?) -> String {
        imageSize.map { row.subtitle + " · " + $0.label } ?? row.subtitle
    }

    // MARK: - Derived state

    /// What the header above the entries says: the selection, then the notes of the last actions.
    public var header: String {
        [baseHeader, exportNote, secretNote, snippetNote, imageNote].filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    public var sidebarRows: [SidebarRow] {
        var result: [SidebarRow] = [.all]
        switch mode {
        case .days:
            for section in timeline.sections {
                let isExpanded = !collapsedDays.contains(section.day)
                result.append(.day(section, isExpanded: isExpanded))
                if isExpanded { result += section.sessions.map(SidebarRow.session) }
            }
        case .topics:
            for topic in topicList {
                let isExpanded = expandedTopics.contains(topic.id)
                result.append(.topic(topic, isExpanded: isExpanded))
                if isExpanded {
                    result += (topicSessions[topic.id] ?? []).map(SidebarRow.session)
                }
            }
        }
        return result
    }

    /// Whether the Pasteboards module is on. While it is off the pasteboard filter and the
    /// pasteboard actions are hidden, and a chosen pasteboard filter is dropped.
    public var pasteboardsEnabled = true {
        didSet {
            if !pasteboardsEnabled, pasteboardFilterID != nil { setPasteboardFilter(id: nil) }
        }
    }

    public var pasteboardFilter: NamedPasteboard? {
        pasteboardChoices.first { $0.id == pasteboardFilterID }
    }

    public var selectedRow: EntryRow? { rows.first { $0.id == selectedRowID } }

    public var canLoadMoreSessions: Bool {
        switch mode {
        case .days: !daysExhausted
        case .topics: topicList.count >= topicLimit
        }
    }

    // MARK: - Showing

    /// Starts over: an empty search, fresh lists and a fingerprint to compare changes with.
    public func open() {
        query = ""
        lastDeletedID = nil
        reloadChoices()
        reloadSidebar()
        reloadRows()
        shownChangeToken = try? browser.changeToken()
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

    /// Reloads the lists and puts the selection back.
    func refreshKeepingView() {
        let keptContentID = selectedRow?.row.contentID
        reloadChoices()
        reloadSidebar()
        // A merged topic is gone; keeping it selected would show an empty list.
        if case .topic(let id) = selectedItem, topicList.count < topicLimit,
            !topicList.contains(where: { $0.id == id })
        {
            selectedItem = .all
        }
        baseHeader = header(for: selectedItem)
        reloadRows()
        if let keptContentID { reselect(contentID: keptContentID) }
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

    // MARK: - Sidebar

    /// Starts over with the first page of the current mode.
    func reloadSidebar() {
        timeline = DayTimeline(calendar: calendar)
        daysExhausted = false
        topicLimit = Self.topicPageSize
        topicList = []
        switch mode {
        case .days: loadMoreSessions()
        case .topics: reloadTopics()
        }
    }

    /// The next page of days or topics; the sidebar asks for it when its last row shows.
    public func loadMoreSessions() {
        switch mode {
        case .days: loadMoreDays()
        case .topics: loadMoreTopics()
        }
    }

    private func loadMoreDays() {
        guard mode == .days, !daysExhausted else { return }
        do {
            let page = try browser.sessions(
                limit: Self.sessionPageSize, after: timeline.last, entity: entityFilter)
            if page.count < Self.sessionPageSize { daysExhausted = true }
            timeline.append(page)
        } catch {
            daysExhausted = true
            Self.logger.error("Days failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func reloadTopics() {
        do {
            let loaded = try browser.topics(limit: topicLimit, entity: entityFilter)
            // A topic whose summary changed has other sessions than the ones kept.
            let known = Dictionary(uniqueKeysWithValues: topicList.map { ($0.id, $0) })
            for topic in loaded where known[topic.id] != topic { topicSessions[topic.id] = nil }
            topicList = loaded
            topicSessions = topicSessions.filter { id, _ in loaded.contains { $0.id == id } }
            for id in expandedTopics where topicSessions[id] == nil { loadSessions(ofTopic: id) }
        } catch {
            Self.logger.error("Topics failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func loadMoreTopics() {
        guard mode == .topics, topicList.count >= topicLimit else { return }
        topicLimit += Self.topicPageSize
        reloadTopics()
    }

    private func loadSessions(ofTopic id: Int64) {
        do {
            topicSessions[id] = try browser.sessions(inTopic: id, entity: entityFilter)
        } catch {
            Self.logger.error(
                "Topic sessions failed: \(String(describing: error), privacy: .public)")
            topicSessions[id] = []
        }
    }

    public func toggleDay(_ day: Date) {
        if collapsedDays.contains(day) {
            collapsedDays.remove(day)
        } else {
            collapsedDays.insert(day)
        }
    }

    public func toggleTopic(_ id: Int64) {
        if expandedTopics.contains(id) {
            expandedTopics.remove(id)
        } else {
            expandedTopics.insert(id)
            if topicSessions[id] == nil { loadSessions(ofTopic: id) }
        }
    }

    public func setMode(_ newMode: ClipboardMode) {
        guard newMode != mode else { return }
        mode = newMode
        selectedItem = .all
        baseHeader = ""
        exportNote = ""
        reloadSidebar()
        reloadRows()
    }

    public func setEntityFilter(_ filter: EntityFilter?) {
        guard filter != entityFilter else { return }
        entityFilter = filter
        reloadTopicFilterChoices()
        topicSessions = [:]
        selectedItem = .all
        baseHeader = ""
        exportNote = ""
        reloadSidebar()
        reloadRows()
    }

    public func setPasteboardFilter(id: Int64?) {
        pasteboardFilterID = id
        reloadRows()
    }

    /// Narrows the entries to those copied in a session of this topic, together with the
    /// selection, the search and the pasteboard filter.
    ///
    /// Why it exists next to the "Nach Themen" view: that view only selects one topic in the
    /// sidebar and replaces the day grouping. The filter works in either view, so a topic can be
    /// combined with a day or session, a pasteboard and the search, and it stays when the
    /// sidebar is switched. The entity filter narrows the offered topics.
    ///
    /// A topic chosen in the sidebar is the more specific choice, so the two never disagree:
    /// choosing one clears the other.
    public func setTopicFilter(id: Int64?) {
        guard id != topicFilterID else { return }
        topicFilterID = id
        if id != nil, case .topic = selectedItem {
            selectedItem = .all
            baseHeader = ""
            exportNote = ""
        }
        reloadRows()
    }

    public func select(_ item: SidebarItem) {
        selectedItem = item
        if case .topic = item { topicFilterID = nil }
        baseHeader = header(for: item)
        exportNote = ""
        reloadRows()
    }

    // MARK: - Headers

    private func session(withID id: Int64) -> SessionSummary? {
        for section in timeline.sections {
            if let found = section.sessions.first(where: { $0.id == id }) { return found }
        }
        for sessions in topicSessions.values {
            if let found = sessions.first(where: { $0.id == id }) { return found }
        }
        return nil
    }

    private func header(for item: SidebarItem) -> String {
        let format = ClipboardFormat()
        switch item {
        case .all:
            return ""
        case .day(let day):
            guard let section = timeline.sections.first(where: { $0.day == day }) else {
                return format.dayTitle(day)
            }
            let count = section.sessions.count
            // The last day may continue on pages that are not loaded yet.
            let isIncomplete = section == timeline.sections.last && !daysExhausted
            let sessionCount =
                count == 1 && !isIncomplete
                ? "1 Session" : "\(count)\(isIncomplete ? "+" : "") Sessions"
            return "\(format.dayTitle(day)) · \(sessionCount)"
        case .session(let id):
            return session(withID: id).map(sessionHeader) ?? ""
        case .topic(let id):
            guard let topic = topicList.first(where: { $0.id == id }) else { return "" }
            let words = topic.keywords.joined(separator: ", ")
            return "\(topic.label) · \(format.topicSubtitle(topic))"
                + (words.isEmpty ? "" : "\nBegriffe: \(words)")
        }
    }

    private func sessionHeader(_ session: SessionSummary) -> String {
        let format = ClipboardFormat()
        var header = "\(format.dateTime(session.startedAt)) · \(session.explanation)"
        do {
            if let topic = try browser.topicInfo(ofSession: session.id) {
                header += "\nThema: \(topic.label) – \(topic.reason)"
                if topic.isLocked { header += " (von Hand zugeordnet)" }
            }
        } catch {
            Self.logger.error("Topic info failed: \(String(describing: error), privacy: .public)")
        }
        return header
    }

    // MARK: - Entries

    public func setQuery(_ text: String) {
        guard text != query else { return }
        query = text
        reloadRows()
    }

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Whether the list shows the entries of one session in order, so more pages can follow.
    private var isPagedSession: Bool {
        if trimmedQuery.isEmpty, pasteboardFilterID == nil, topicFilterID == nil,
            case .session = selectedItem
        {
            return true
        }
        return false
    }

    func reloadRows() {
        let format = ClipboardFormat()
        entryCursor = nil
        entriesExhausted = true
        searchRowLimit = Self.searchLimit
        do {
            if isPagedSession, case .session(let id) = selectedItem {
                let page = try browser.entries(inSession: id, limit: Self.entryPageSize)
                setRows(page.map { ClipboardRow(entry: $0, format: format) })
                entryCursor = page.last
                entriesExhausted = page.count < Self.entryPageSize
            } else {
                let hits = try searchHits(limit: searchRowLimit)
                setRows(hits.map { ClipboardRow(hit: $0, format: format) })
                entriesExhausted = hits.count < searchRowLimit
            }
        } catch {
            Self.logger.error("Entries failed: \(String(describing: error), privacy: .public)")
            setRows([])
        }
        selectedRowID = nil
        showNoDetail()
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
        var filter = selectedItem.scope.filter(limit: limit)
        filter.pasteboardID = pasteboardFilterID
        if let topicFilterID { filter.topicID = topicFilterID }
        return try search.search(trimmedQuery, filter: filter)
    }

    /// The next page of entries; the list asks for it when its last row shows. A session's
    /// entries come page by page after the last one shown; other lists (a day, a topic, a
    /// search, a pasteboard) ask the search again for one more page of hits, which keeps the
    /// rows already shown and their selection.
    public func loadMoreEntries() {
        guard !entriesExhausted else { return }
        guard isPagedSession, case .session(let id) = selectedItem else {
            loadMoreHits()
            return
        }
        do {
            let page = try browser.entries(
                inSession: id, limit: Self.entryPageSize, after: entryCursor)
            let format = ClipboardFormat()
            entriesExhausted = page.count < Self.entryPageSize
            guard let last = page.last else { return }
            entryCursor = last
            let start = rows.count
            rows += page.enumerated().map {
                EntryRow(
                    id: start + $0.offset, row: ClipboardRow(entry: $0.element, format: format))
            }
        } catch {
            entriesExhausted = true
            Self.logger.error("More entries failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func loadMoreHits() {
        let limit = searchRowLimit + Self.searchLimit
        do {
            let hits = try searchHits(limit: limit)
            searchRowLimit = limit
            entriesExhausted = hits.count < limit
            let format = ClipboardFormat()
            guard hits.count > rows.count else { return }
            let start = rows.count
            rows += hits[start...].enumerated().map {
                EntryRow(id: start + $0.offset, row: ClipboardRow(hit: $0.element, format: format))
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
        parkedSecret = nil
        snippetNote = ""
        imageNote = ""
        pasteboardMemberships = []
    }

    func showDetail(contentID: Int64) {
        lastDeletedID = nil
        secretNote = ""
        snippetNote = ""
        imageNote = ""
        do {
            guard let loaded = try browser.detail(contentID: contentID) else {
                showNoDetail()
                return
            }
            detail = loaded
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

    /// The lines under the entry text: copies, formatting, secret state, places, entities, score.
    public static func infoLines(for entry: EntryDetail, imageSize: PixelSize? = nil) -> [String] {
        let format = ClipboardFormat()
        var lines = imageSize.map { ["Grösse: \($0.label)"] } ?? []
        lines.append("\(entry.occurrenceCount)× kopiert")
        if !entry.flavourTypes.isEmpty {
            let names = entry.flavourTypes.map { $0 == RichFlavour.rtf ? "RTF" : "HTML" }
            lines.append("Enthält Formatierung (\(names.joined(separator: ", "))).")
        }
        if entry.kind == ContentKind.secret.rawValue {
            lines.append("Gesichertes Secret: der Wert liegt im Schlüsselbund, nicht hier.")
        }
        for occurrence in entry.occurrences {
            let place = [occurrence.appName, occurrence.windowTitle, occurrence.url]
                .compactMap { $0 }.joined(separator: " · ")
            lines.append(
                "• \(format.dateTime(occurrence.copiedAt))" + (place.isEmpty ? "" : " · \(place)"))
        }
        if entry.occurrenceCount > entry.occurrences.count {
            lines.append("• … und \(entry.occurrenceCount - entry.occurrences.count) ältere")
        }
        if !entry.entities.isEmpty {
            lines.append(
                "Erkannt: "
                    + entry.entities.map {
                        "\(ClipboardFormat.entityKindName($0.kind)) \($0.value)"
                    }
                    .joined(separator: ", "))
        }
        if let score = entry.score {
            lines.append("")
            lines.append("Warum so wichtig:")
            lines += format.scoreLines(score).map { "  \($0)" }
        }
        return lines
    }
}
