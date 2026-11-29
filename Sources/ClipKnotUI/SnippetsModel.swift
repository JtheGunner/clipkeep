import ClipKnotCore
import Foundation
import Observation
import os

/// The state of the snippets area: every snippet, the filters and order, the selected snippet
/// with its variants and comment, and the actions on it.
@MainActor @Observable
public final class SnippetsModel {
    private nonisolated static let logger = Logger(
        subsystem: "li.wuermli.clipknot", category: "snippets")

    /// More than anyone collects by hand; the area keeps them all in memory.
    private static let loadLimit = 10_000

    public private(set) var all: [Snippet] = []
    public private(set) var shown: [Snippet] = []
    public private(set) var topics: [SnippetTopicCount] = []
    public private(set) var selectedID: Int64?
    /// The variants of the selected snippet, newest first; empty when it has only one text or
    /// the lookup failed.
    public private(set) var variants: [SnippetVariant] = []
    public var variantIndex = 0
    /// The comment field; saved with `commitComment()` when editing ends or the selection moves.
    public var commentDraft = ""
    /// A message about the last action, in words for the user; nil when there is none.
    public private(set) var notice: String?
    public private(set) var loadFailed = false

    public var query = SnippetExplorerQuery() {
        didSet { if query != oldValue { queryChanged(from: oldValue) } }
    }

    private let store: SnippetStore
    private let creator: SnippetCreator
    private let copyWriter: OwnCopyWriter
    private var topicByID: [Int64: String] = [:]
    /// The snippet whose comment the field shows, so an edit is saved to that snippet even if
    /// the selection has moved by the time it is committed.
    private var commentTargetID: Int64?
    /// The comment and variant count of the selected snippet as the draft and the picker were
    /// last filled, to tell an untouched draft from an edit when the list is reloaded.
    private var loadedComment = ""
    private var loadedVariantCount = 0

    public init(store: SnippetStore, copyWriter: OwnCopyWriter = OwnCopyWriter()) {
        self.store = store
        creator = SnippetCreator(store: store)
        self.copyWriter = copyWriter
    }

    // MARK: - Reading

    public var selected: Snippet? { shown.first { $0.id == selectedID } }

    public func topic(of snippet: Snippet) -> String? { topicByID[snippet.id] }

    /// The text of the chosen variant, or of the snippet itself when it has none to choose from.
    /// The detail view and "Kopieren" both read it, so the text shown is the text copied.
    public var displayedText: String {
        guard let selected else { return "" }
        return variants.indices.contains(variantIndex) ? variants[variantIndex].text : selected.text
    }

    public var countText: String {
        let total = all.count
        if shown.count == total { return total == 1 ? "1 Snippet" : "\(total) Snippets" }
        return "\(shown.count) von \(total) Snippets"
    }

    /// What the detail area says while nothing is selected.
    public var emptySelectionMessage: String {
        if loadFailed { return "Snippets konnten nicht geladen werden." }
        if all.isEmpty {
            return
                "Noch keine Snippets. Kopierter Shell-, SQL- und YAML-Code erscheint hier automatisch."
        }
        return shown.isEmpty ? "Kein Snippet passt zu den Filtern." : ""
    }

    /// The syntax check of the displayed variant of the selected snippet.
    public var syntaxCheck: SnippetCheck {
        guard let snippet = selected else { return .notChecked }
        return SnippetValidator.check(displayedText, language: snippet.language)
    }

    /// The info line for the selected snippet, led by the syntax check of the displayed variant.
    public var infoLine: String {
        ([syntaxCheck.statusText].compactMap { $0 } + detailParts).joined(separator: " · ")
    }

    /// The info line without the syntax check, which the view shows apart with colour and icon.
    public var detailLine: String { detailParts.joined(separator: " · ") }

    private var detailParts: [String] {
        guard let snippet = selected else { return [] }
        var parts: [String] = []
        parts.append(Self.languageName(snippet.language))
        if snippet.variantCount > 1 { parts.append("\(snippet.variantCount) Varianten") }
        if let topic = topicByID[snippet.id] { parts.append("Thema: \(topic)") }
        parts.append("angelegt \(Self.absoluteDates.string(from: snippet.createdAt))")
        parts.append("zuletzt genutzt \(Self.absoluteDates.string(from: snippet.lastCopiedAt))")
        parts.append(Self.originName(snippet.origin))
        if let app = snippet.appName { parts.append("aus \(app)") }
        return parts
    }

    public func variantTitle(at index: Int) -> String {
        guard variants.indices.contains(index) else { return "" }
        let variant = variants[index]
        return SnippetExplorer.variantMenuTitle(
            position: index + 1, text: variant.text, copyCount: variant.copyCount,
            age: Self.relativeDates.localizedString(for: variant.lastCopiedAt, relativeTo: Date()))
    }

    public func guessLanguage(_ text: String) -> SnippetLanguage { creator.guessLanguage(text) }

    // MARK: - Loading and selecting

    /// Reads the snippets again, keeping the selection while the snippet is still listed.
    public func reload() {
        commitComment()
        load(selecting: selectedID)
    }

    public func select(_ id: Int64?) {
        notice = nil
        commitComment()
        selectedID = id.flatMap { id in shown.contains { $0.id == id } ? id : nil }
        selectionChanged()
    }

    public func setSort(_ key: SnippetSortKey, ascending: Bool) {
        query.sortKey = key
        query.ascending = ascending
    }

    // MARK: - Actions

    public func copySelected() {
        guard selected != nil else { return }
        copyWriter.copy(displayedText)
    }

    public func deleteSelected() {
        guard let snippet = selected else { return }
        do {
            _ = try store.delete(id: snippet.id)
        } catch {
            Self.logger.error(
                "Deleting a snippet failed: \(String(describing: error), privacy: .public)")
            notice = "Das Snippet konnte nicht gelöscht werden."
            return
        }
        selectedID = nil
        selectionChanged()
        load(selecting: nil)
    }

    /// Saves the edited comment to the snippet it was loaded for, then reloads so the list and
    /// its search text pick it up.
    public func commitComment() {
        guard let id = commentTargetID, let snippet = all.first(where: { $0.id == id }) else {
            return
        }
        let edited = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard edited != (snippet.comment ?? "") else { return }
        do {
            switch try creator.setComment(id: id, comment: edited) {
            case .saved, .cleared: notice = nil
            case .notFound: notice = "Das Snippet existiert nicht mehr."
            case .residualSecret:
                // Nothing is stored; the typed text stays in the field so it can be fixed.
                notice = "Der Kommentar enthält ein Geheimnis, das nicht entfernt werden konnte."
                return
            }
        } catch {
            Self.logger.error(
                "Saving a snippet comment failed: \(String(describing: error), privacy: .public)")
            notice = "Der Kommentar konnte nicht gespeichert werden."
            return
        }
        let message = notice
        load(selecting: selectedID)
        syncDraftFromSelected()
        notice = message
    }

    /// Replaces the text of the shown variant. Returns why it was refused, or nil when it was
    /// stored. The selection and the chosen variant stay.
    public func saveEditedText(_ text: String) -> String? {
        guard let snippet = selected else { return "Kein Snippet ausgewählt." }
        commitComment()
        let outcome: SnippetTextEditOutcome
        do {
            let variantID: Int64
            if variants.indices.contains(variantIndex) {
                variantID = variants[variantIndex].id
            } else if let only = try store.variants(of: snippet.id).first {
                variantID = only.id
            } else {
                return "Das Snippet existiert nicht mehr."
            }
            outcome = try creator.editText(ofVariant: variantID, to: text)
        } catch {
            Self.logger.error(
                "Editing a snippet failed: \(String(describing: error), privacy: .public)")
            return "Das Snippet konnte nicht gespeichert werden."
        }
        switch outcome {
        case .saved: break
        case .empty: return "Der Text ist leer."
        case .tooLarge: return "Der Text ist zu gross für ein Snippet."
        case .residualSecret:
            return "Der Text enthält ein Geheimnis, das nicht entfernt werden konnte."
        case .duplicate: return "Eine andere Variante dieses Snippets hat genau diesen Text."
        case .differentShape:
            return
                "Die Änderung verändert den Aufbau des Snippets so stark, dass der Text nicht mehr zu seinen anderen Varianten passt. Lege dafür ein neues Snippet an."
        case .shapeTaken:
            return "Ein anderes Snippet hat schon diesen Aufbau. Lösche eines von beiden."
        case .notFound: return "Das Snippet existiert nicht mehr."
        }
        load(selecting: snippet.id)
        loadVariants(of: selected)
        return nil
    }

    /// Adds a snippet by hand. Returns why it was refused, or nil when it was stored or joined an
    /// existing one. The filters are cleared so the new snippet cannot be hidden by them.
    public func create(text: String, language: SnippetLanguage, comment: String) -> String? {
        commitComment()
        let outcome: SnippetCreateOutcome
        do {
            outcome = try creator.create(text: text, language: language, comment: comment)
        } catch {
            Self.logger.error(
                "Creating a snippet failed: \(String(describing: error), privacy: .public)")
            return "Das Snippet konnte nicht gespeichert werden."
        }
        let snippetID: Int64
        var message: String?
        switch outcome {
        case .empty: return "Der Text ist leer."
        case .tooLarge: return "Der Text ist zu gross für ein Snippet."
        case .residualSecret:
            return "Der Text enthält ein Geheimnis, das nicht entfernt werden konnte."
        case .commentResidualSecret:
            return "Der Kommentar enthält ein Geheimnis, das nicht entfernt werden konnte."
        case .created(let id): snippetID = id
        case .joined(let id, let commentKept):
            snippetID = id
            message =
                commentKept
                ? "Zu einem bestehenden Snippet hinzugefügt. Der bestehende Kommentar wurde beibehalten."
                : "Zu einem bestehenden Snippet hinzugefügt."
        }
        query.text = ""
        query.language = nil
        query.topic = nil
        load(selecting: snippetID)
        notice = message
        return nil
    }

    // MARK: - Private

    private func load(selecting id: Int64?) {
        loadFailed = false
        do {
            all = try store.list(limit: Self.loadLimit)
        } catch {
            Self.logger.error(
                "Loading snippets failed: \(String(describing: error), privacy: .public)")
            all = []
            loadFailed = true
        }
        topicByID = Dictionary(
            all.compactMap { snippet in SnippetTopic.of(snippet).map { (snippet.id, $0) } },
            uniquingKeysWith: { first, _ in first })
        refilter(keeping: id)
    }

    private func queryChanged(from old: SnippetExplorerQuery) {
        // A comment still being edited is saved before the list underneath changes.
        commitComment()
        if query.language != old.language { dropVanishedTopic() }
        refilter(keeping: selectedID)
    }

    private func dropVanishedTopic() {
        let available = SnippetExplorer.topics(in: all, language: query.language)
        if let current = query.topic, !available.contains(where: { $0.name == current }) {
            query.topic = nil
        }
    }

    private func refilter(keeping id: Int64?) {
        topics = SnippetExplorer.topics(in: all, language: query.language)
        if let current = query.topic, !topics.contains(where: { $0.name == current }) {
            query.topic = nil
            return  // the assignment above refilters
        }
        shown = SnippetExplorer.apply(query, to: all)
        let kept = id.flatMap { id in shown.contains { $0.id == id } ? id : nil }
        let changed = kept != selectedID
        selectedID = kept
        if changed {
            selectionChanged()
        } else {
            refreshSelectedSnippet()
        }
    }

    /// The selected snippet may have changed underneath (a capture added a variant, a join set
    /// its comment): refill what is still untouched, never an edit in progress.
    private func refreshSelectedSnippet() {
        guard let snippet = selected else { return }
        let draft = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft == loadedComment { syncDraftFromSelected() }
        if snippet.variantCount != loadedVariantCount { loadVariants(of: snippet) }
    }

    private func syncDraftFromSelected() {
        guard let snippet = selected else { return }
        commentDraft = snippet.comment ?? ""
        loadedComment = commentDraft
    }

    private func selectionChanged() {
        commentTargetID = selectedID
        loadedComment = ""
        commentDraft = ""
        syncDraftFromSelected()
        variants = []
        variantIndex = 0
        loadVariants(of: selected)
    }

    /// Fills the variants of a snippet that has several texts. The chosen variant stays chosen
    /// while it still exists.
    private func loadVariants(of snippet: Snippet?) {
        loadedVariantCount = snippet?.variantCount ?? 0
        variants = []
        guard let snippet, snippet.variantCount > 1 else {
            variantIndex = 0
            return
        }
        do {
            let loaded = try store.variants(of: snippet.id)
            variants = loaded.count > 1 ? loaded : []
        } catch {
            Self.logger.error(
                "Loading snippet variants failed: \(String(describing: error), privacy: .public)")
        }
        if !variants.indices.contains(variantIndex) { variantIndex = 0 }
    }

    private static let relativeDates: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.unitsStyle = .short
        return formatter
    }()

    private static let absoluteDates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    public static func relativeDate(_ date: Date) -> String {
        relativeDates.localizedString(for: date, relativeTo: Date())
    }

    public static func absoluteDate(_ date: Date) -> String { absoluteDates.string(from: date) }

    public static func originName(_ origin: SnippetOrigin) -> String {
        switch origin {
        case .clipboard: "aus der Zwischenablage übernommen"
        case .manual: "von Hand hinzugefügt"
        case .auto: "automatisch erfasst"
        }
    }

    public static func languageName(_ language: SnippetLanguage) -> String {
        switch language {
        case .shell: "Shell"
        case .sql: "SQL"
        case .yaml: "YAML"
        }
    }
}

extension Snippet: Identifiable {}
