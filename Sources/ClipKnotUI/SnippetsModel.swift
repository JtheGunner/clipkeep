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
    /// The snippet that already has the structure a refused language change would have
    /// produced, while the notice about it is shown.
    public private(set) var collidingSnippetID: Int64?

    public var query = SnippetExplorerQuery() {
        didSet { if query != oldValue { queryChanged(from: oldValue) } }
    }

    /// Called after a snippet was copied.
    @ObservationIgnored public var onCopied: @MainActor (CopiedItem) -> Void = { _ in }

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
        parts.append("angelegt \(AreaDateFormat.absolute(snippet.createdAt))")
        parts.append("zuletzt genutzt \(AreaDateFormat.absolute(snippet.lastCopiedAt))")
        parts.append(Self.originName(snippet.origin))
        if let app = snippet.appName { parts.append("aus \(app)") }
        return parts
    }

    /// A labelled fact about the selected snippet, shown in the info column of the detail.
    public struct Fact: Equatable, Sendable {
        public let label: String
        public let value: String
    }

    /// The facts of the selected snippet as labelled fields, in reading order. Empty without a
    /// selection. The app is left out when unknown.
    public var detailFacts: [Fact] {
        guard let snippet = selected else { return [] }
        var facts = [
            Fact(label: "Angelegt", value: AreaDateFormat.absolute(snippet.createdAt)),
            Fact(label: "Zuletzt genutzt", value: AreaDateFormat.absolute(snippet.lastCopiedAt)),
            Fact(label: "Häufigkeit", value: "\(snippet.copyCount)×"),
            Fact(label: "Herkunft", value: Self.originName(snippet.origin)),
        ]
        if let app = snippet.appName { facts.append(Fact(label: "App", value: app)) }
        return facts
    }

    public func variantTitle(at index: Int) -> String {
        guard variants.indices.contains(index) else { return "" }
        let variant = variants[index]
        return SnippetExplorer.variantMenuTitle(
            position: index + 1, text: variant.text, copyCount: variant.copyCount,
            age: AreaDateFormat.relative(variant.lastCopiedAt))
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
        collidingSnippetID = nil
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
        guard selected != nil, copyWriter.copy(displayedText) else { return }
        onCopied(.snippet)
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
    /// Returns false when the comment could not be saved and the draft is still unsaved, so an
    /// action that must not lose it can stop.
    @discardableResult
    public func commitComment() -> Bool {
        guard let id = commentTargetID, let snippet = all.first(where: { $0.id == id }) else {
            return true
        }
        let edited = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard edited != (snippet.comment ?? "") else { return true }
        do {
            switch try creator.setComment(id: id, comment: edited) {
            case .saved, .cleared: notice = nil
            case .notFound: notice = "Das Snippet existiert nicht mehr."
            case .residualSecret:
                // Nothing is stored; the typed text stays in the field so it can be fixed.
                notice = "Der Kommentar enthält ein Geheimnis, das nicht entfernt werden konnte."
                return false
            }
        } catch {
            Self.logger.error(
                "Saving a snippet comment failed: \(String(describing: error), privacy: .public)")
            notice = "Der Kommentar konnte nicht gespeichert werden."
            return false
        }
        let message = notice
        load(selecting: selectedID)
        syncDraftFromSelected()
        notice = message
        return true
    }

    /// Moves a snippet to another language. Returns why it was refused, or nil when it was
    /// changed (or already had that language). A collision with another snippet is refused and
    /// remembered in `collidingSnippetID`, so the view can offer to show it.
    @discardableResult
    public func changeLanguage(of id: Int64, to language: SnippetLanguage) -> String? {
        guard commitComment() else { return notice }
        collidingSnippetID = nil
        let outcome: SnippetLanguageChangeOutcome
        do {
            outcome = try creator.changeLanguage(of: id, to: language)
        } catch {
            Self.logger.error(
                "Changing a snippet language failed: \(String(describing: error), privacy: .public)"
            )
            return refuse("Die Sprache konnte nicht geändert werden.")
        }
        switch outcome {
        case .changed: break
        case .unchanged: return nil
        case .differentShape:
            return refuse(
                "Die Varianten dieses Snippets haben als \(Self.languageName(language)) nicht mehr denselben Aufbau. Die Sprache bleibt, wie sie ist."
            )
        case .shapeTaken(let existingID):
            collidingSnippetID = existingID
            return refuse(
                "Ein anderes Snippet hat als \(Self.languageName(language)) schon diesen Aufbau. Die Sprache bleibt, wie sie ist."
            )
        case .notFound: return refuse("Das Snippet existiert nicht mehr.")
        }
        notice = nil
        reloadKeepingVisible(id)
        return nil
    }

    /// Files a snippet under a topic of the user's choosing; nil, empty or blank goes back to
    /// the topic read from the text. Returns why it was refused, or nil when it was stored.
    @discardableResult
    public func setTopic(_ topic: String?, ofSnippet id: Int64) -> String? {
        guard commitComment() else { return notice }
        collidingSnippetID = nil
        let outcome: SnippetTopicOutcome
        do {
            outcome = try creator.setTopic(id: id, topic: topic)
        } catch {
            Self.logger.error(
                "Setting a snippet topic failed: \(String(describing: error), privacy: .public)")
            return refuse("Das Thema konnte nicht gespeichert werden.")
        }
        switch outcome {
        case .saved, .cleared: break
        case .residualSecret:
            return refuse("Das Thema enthält ein Geheimnis, das nicht entfernt werden konnte.")
        case .notFound: return refuse("Das Snippet existiert nicht mehr.")
        }
        notice = nil
        reloadKeepingVisible(id)
        return nil
    }

    /// Selects the snippet a refused language change collided with, clearing the filters when
    /// they hide it.
    public func showCollidingSnippet() {
        guard let id = collidingSnippetID else { return }
        notice = nil
        collidingSnippetID = nil
        reloadKeepingVisible(id)
    }

    /// The topic read from the text, which applies while none is chosen.
    public func derivedTopic(of snippet: Snippet) -> String? { SnippetTopic.derived(snippet) }

    /// Every topic in use over all languages, most frequent first, as suggestions for the topic
    /// field.
    public var topicSuggestions: [String] {
        SnippetExplorer.topics(in: all, language: nil).map(\.name)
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
        clearFilters()
        load(selecting: snippetID)
        notice = message
        return nil
    }

    // MARK: - Private

    /// Sets the message and returns it.
    private func refuse(_ message: String) -> String {
        notice = message
        return message
    }

    /// Reads the snippets again and selects this one. A change can move a snippet out of the
    /// active filters (its topic or language no longer matches), so the filters are cleared
    /// then, as `create` does, and the snippet stays selected and visible.
    private func reloadKeepingVisible(_ id: Int64) {
        load(selecting: id)
        if !shown.contains(where: { $0.id == id }) {
            clearFilters()
            load(selecting: id)
        }
        // Dropping a vanished topic filter refilters with the old selection, so it may be lost.
        if selectedID != id { select(id) }
        loadVariants(of: selected)
    }

    private func clearFilters() {
        query.text = ""
        query.language = nil
        query.topic = nil
    }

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

    public static func originName(_ origin: SnippetOrigin) -> String {
        switch origin {
        case .clipboard: "aus der Zwischenablage übernommen"
        case .manual: "von Hand hinzugefügt"
        case .auto: "automatisch erfasst"
        }
    }

    /// The short code on the tile in front of a snippet.
    public static func languageCode(_ language: SnippetLanguage) -> String {
        switch language {
        case .shell: "SH"
        case .sql: "SQL"
        case .yaml: "YML"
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
