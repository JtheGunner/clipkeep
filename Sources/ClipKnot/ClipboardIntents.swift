import AppIntents
import ClipKnotCore
import ClipKnotWire

// The actions of the Shortcuts app. They only translate parameters and results; `ScriptActions`
// holds the rules. `scripts/bundle-app.sh` extracts their metadata from this module and checks
// the bundle for each of these type names.

/// A search hit, passed to the next action of a shortcut.
struct ClipboardEntryEntity: TransientAppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        "Zwischenablage-Eintrag"
    }

    @Property(title: "ID") var entryID: Int
    @Property(title: "Art") var kind: String
    @Property(title: "Kopiert am") var copiedAt: Date
    @Property(title: "Vorschau") var preview: String

    init() {}

    init(_ entry: ScriptEntry) {
        entryID = Int(entry.id)
        kind = entry.kind
        copiedAt = entry.copiedAt
        preview = entry.preview
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(preview)", subtitle: "\(kind) · \(entryID)")
    }
}

extension ScriptActionError: CustomLocalizedStringResourceConvertible {
    public var localizedStringResource: LocalizedStringResource { "\(message)" }
}

struct SearchEntriesIntent: AppIntent {
    static let title: LocalizedStringResource = "Zwischenablage durchsuchen"
    static let description = IntentDescription(
        "Sucht in der Zwischenablage-Historie von ClipKnot.")
    static let openAppWhenRun = false

    @Parameter(title: "Suchtext")
    var query: String

    @Parameter(title: "Höchstanzahl", default: 20, inclusiveRange: (1, 100))
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Zwischenablage nach \(\.$query) durchsuchen") {
            \.$limit
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[ClipboardEntryEntity]> {
        let entries = try await ScriptActions.shared.search(query, limit: limit)
        return .result(value: entries.map(ClipboardEntryEntity.init))
    }
}

struct ReadEntryIntent: AppIntent {
    static let title: LocalizedStringResource = "Eintrag lesen"
    static let description = IntentDescription(
        "Liefert den Text eines Eintrags der Zwischenablage-Historie.")
    static let openAppWhenRun = false

    @Parameter(title: "ID")
    var entryID: Int

    @Parameter(title: "Filter")
    var filter: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Eintrag \(\.$entryID) lesen") {
            \.$filter
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let text = try await ScriptActions.shared.text(id: Int64(entryID), filter: filter)
        return .result(value: text)
    }
}

struct AddTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Eintrag hinzufügen"
    static let description = IntentDescription(
        "Legt einen Text in der Zwischenablage-Historie ab und liefert seine ID.")
    static let openAppWhenRun = false

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true))
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$text) zu ClipKnot hinzufügen")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<Int> {
        let id = try await ScriptActions.shared.add(text)
        return .result(value: Int(id))
    }
}

struct CopyEntryIntent: AppIntent {
    static let title: LocalizedStringResource = "Eintrag kopieren"
    static let description = IntentDescription(
        "Legt den Text eines Eintrags in die Zwischenablage.")
    static let openAppWhenRun = false

    @Parameter(title: "ID")
    var entryID: Int

    @Parameter(title: "Filter")
    var filter: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Eintrag \(\.$entryID) kopieren") {
            \.$filter
        }
    }

    func perform() async throws -> some IntentResult {
        try await ScriptActions.shared.copy(id: Int64(entryID), filter: filter)
        return .result()
    }
}
