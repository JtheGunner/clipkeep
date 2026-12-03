import Foundation

/// The palette's side of the next-paste suggestions: the rows its suggestion mode shows first, and
/// the log of what was pasted where that feeds them. Both do nothing while the user has switched
/// the suggestions off, so no paste is logged then.
public struct PasteSuggestions: Sendable {
    private let database: Database
    private let control: PasteControl
    private let suggester: NextPasteSuggester

    public init(
        database: Database, control: PasteControl,
        configuration: SuggestionConfiguration = .default
    ) {
        self.database = database
        self.control = control
        suggester = NextPasteSuggester(database: database, configuration: configuration)
    }

    /// The suggested entries for a paste into `targetBundleID`, best first; empty when switched off.
    public func rows(targetBundleID: String?, now: Date = Date()) throws -> [PaletteRow] {
        guard control.suggestsNextPaste else { return [] }
        let suggestions = try suggester.suggestions(
            for: SuggestionContext(targetBundleID: targetBundleID, now: now))
        let hits = try SearchService(database: database).hits(ids: suggestions.map(\.contentID))
        let reasons = Dictionary(
            uniqueKeysWithValues: suggestions.map { ($0.contentID, $0.reasons) })
        return hits.map {
            PaletteRow(hit: $0, now: now).suggested(because: reasons[$0.contentID] ?? [])
        }
    }

    /// Logs that a clipboard history entry was pasted into an app. Stores ids only, never text.
    public func recordPaste(contentID: Int64, targetBundleID: String?, at date: Date = Date())
        throws
    {
        guard control.suggestsNextPaste else { return }
        try database.write { connection in
            try connection.execute(
                "INSERT INTO paste_events (content_id, pasted_at, app_bundle_id) VALUES (?, ?, ?)",
                [.int(contentID), SQLValue(date), SQLValue(targetBundleID)])
        }
    }
}
