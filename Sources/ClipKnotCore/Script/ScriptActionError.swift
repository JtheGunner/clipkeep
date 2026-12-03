import ClipKnotWire

/// Why an action of the Shortcuts app was refused. The messages are fixed texts and never contain
/// the input, the search text, a filter or stored content.
public enum ScriptActionError: Error, Equatable, Sendable {
    /// The refusal of the script handler.
    case refused(ScriptErrorCode)
    /// The capture rules did not store an added text; `reason` is a `SkipReason` raw value.
    case notStored(reason: String)
    /// The database did not open, or not in time.
    case unavailable

    public var message: String {
        switch self {
        case .refused(let code): Self.message(for: code)
        case .notStored(let reason): Self.message(forSkipped: SkipReason(rawValue: reason))
        case .unavailable: "ClipKnot ist nicht bereit. Öffne ClipKnot und versuche es erneut."
        }
    }

    private static func message(for code: ScriptErrorCode) -> String {
        switch code {
        case .interfaceOff:
            "Die Skript-Schnittstelle ist in ClipKnot ausgeschaltet. Schalte sie in den Einstellungen unter „Skript-Schnittstelle“ ein."
        case .notFound: "Es wurde kein passender Eintrag gefunden."
        case .secret: "Der Eintrag ist ein Secret und wird nicht an Kurzbefehle ausgegeben."
        case .invalidArgument: "Die Aktion enthält einen ungültigen Wert."
        case .tooLarge: "Der Text ist grösser als erlaubt."
        }
    }

    private static func message(forSkipped reason: SkipReason?) -> String {
        switch reason {
        case .secret:
            "Der Text wurde als Secret erkannt und nicht in die Zwischenablage-Historie aufgenommen."
        case .paused: "Nicht gespeichert: Die Erfassung ist pausiert."
        case .tooShort, .empty: "Nicht gespeichert: Der Text ist zu kurz."
        case .tooLong: "Nicht gespeichert: Der Text ist zu lang."
        case .ignoredByRule: "Nicht gespeichert: Eine Erfassungsregel schliesst den Text aus."
        default: "ClipKnot hat den Text nicht gespeichert."
        }
    }
}
