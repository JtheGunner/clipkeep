import ClipKnotCore
import Foundation

/// The details under the entry text, prepared as sections instead of text lines.
struct EntryInfo: Equatable {
    /// One copy of the entry with date, app and place kept apart.
    struct Occurrence: Equatable {
        let date: String
        let app: String?
        let place: String?
    }

    /// The session of the newest copy and the topic it belongs to.
    struct Session: Equatable {
        let change: String?
        let topic: Topic?
    }

    /// A topic with the reason split from its similarity.
    struct Topic: Equatable {
        let label: String
        let reason: String
        /// "83 %", nil when the reason carries none.
        let similarity: String?
        let isManual: Bool
    }

    struct Entity: Equatable {
        let kind: String
        let value: String
    }

    /// Size, copy count, formatting and secret state: short facts without a heading.
    let facts: [String]
    let occurrences: [Occurrence]
    /// How many older copies the list does not show.
    let olderOccurrences: Int
    let sessionChange: String?
    let topic: Topic?
    let entities: [Entity]
    let scoreLines: [String]

    var hasSessionSection: Bool { sessionChange != nil || topic != nil }

    /// The headed sections the info shows, in order; empty ones are left out.
    enum Section: CaseIterable {
        case occurrences, session, entities, score
    }

    var sections: [Section] {
        Section.allCases.filter {
            switch $0 {
            case .occurrences: !occurrences.isEmpty
            case .session: hasSessionSection
            case .entities: !entities.isEmpty
            case .score: !scoreLines.isEmpty
            }
        }
    }

    init(entry: EntryDetail, imageSize: PixelSize? = nil, session: Session? = nil) {
        let format = ClipboardFormat()
        var facts = imageSize.map { ["Grösse: \($0.label)"] } ?? []
        facts.append("\(entry.occurrenceCount)× kopiert")
        if !entry.flavourTypes.isEmpty {
            let names = entry.flavourTypes.map { $0 == RichFlavour.rtf ? "RTF" : "HTML" }
            facts.append("Enthält Formatierung (\(names.joined(separator: ", "))).")
        }
        if entry.kind == ContentKind.secret.rawValue {
            facts.append("Gesichertes Secret: der Wert liegt im Schlüsselbund, nicht hier.")
        }
        self.facts = facts
        occurrences = entry.occurrences.map {
            Occurrence(
                date: format.dateTime($0.copiedAt), app: $0.appName,
                place: [$0.windowTitle, $0.url].compactMap { $0 }.joined(separator: " · ")
                    .nilIfEmpty)
        }
        olderOccurrences = max(0, entry.occurrenceCount - entry.occurrences.count)
        sessionChange = session?.change
        topic = session?.topic
        entities = entry.entities.map {
            Entity(kind: ClipboardFormat.entityKindName($0.kind), value: $0.value)
        }
        scoreLines = entry.score.map(format.scoreLines) ?? []
    }

    private static let similarityPrefix = " (Ähnlichkeit "

    /// Splits the "(Ähnlichkeit 83 %)" ending off the stored reason of a topic.
    static func topic(label: String, reason storedReason: String, isManual: Bool) -> Topic {
        var reason = storedReason
        var similarity: String?
        if reason.hasSuffix(")"),
            let start = reason.range(of: similarityPrefix, options: .backwards)
        {
            similarity = String(reason[start.upperBound...].dropLast())
            reason = String(reason[..<start.lowerBound])
        }
        return Topic(
            label: label, reason: reason, similarity: similarity, isManual: isManual)
    }
}

extension String {
    fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
