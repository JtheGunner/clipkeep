import ClipKnotCore
import CoreGraphics

/// The headed sections of the detail info, in the order they are shown.
enum DetailSection: CaseIterable {
    case history, source, importance
}

/// The details of an entry below its text, split into the sections the detail view shows.
///
/// The model gives each copy as one line holding time and place. The sections separate them: the
/// times belong to the copy history, the app, window and URL to the source. `occurrenceLines`
/// joins them again, so the plain text block reads exactly as it did before the sections existed.
struct DetailInfo: Equatable {
    /// One recorded copy: when it happened and where (app, window, URL; empty when unknown).
    struct Copy: Equatable {
        let time: String
        let place: String
    }

    /// Size, copy count, formatting and secret state.
    let copyLines: [String]
    let copies: [Copy]
    /// The count of copies older than the recorded ones, nil when all are listed.
    let olderLine: String?
    /// The entities found in the text.
    let recognisedLines: [String]
    /// The score breakdown behind the importance; empty when the entry has no score.
    let importanceLines: [String]

    init(entry: EntryDetail, imageSize: PixelSize?) {
        let format = ClipboardFormat()
        var copy = imageSize.map { ["Grösse: \($0.label)"] } ?? []
        copy.append("\(entry.occurrenceCount)× kopiert")
        if !entry.flavourTypes.isEmpty {
            let names = entry.flavourTypes.map { $0 == RichFlavour.rtf ? "RTF" : "HTML" }
            copy.append("Enthält Formatierung (\(names.joined(separator: ", "))).")
        }
        if entry.kind == ContentKind.secret.rawValue {
            copy.append("Gesichertes Secret: der Wert liegt im Schlüsselbund, nicht hier.")
        }
        copyLines = copy

        copies = entry.occurrences.map { occurrence in
            Copy(
                time: format.dateTime(occurrence.copiedAt),
                place: [occurrence.appName, occurrence.windowTitle, occurrence.url]
                    .compactMap { $0 }.joined(separator: " · "))
        }
        olderLine =
            entry.occurrenceCount > entry.occurrences.count
            ? "• … und \(entry.occurrenceCount - entry.occurrences.count) ältere" : nil

        if entry.entities.isEmpty {
            recognisedLines = []
        } else {
            let found = entry.entities.map {
                "\(ClipboardFormat.entityKindName($0.kind)) \($0.value)"
            }
            recognisedLines = ["Erkannt: " + found.joined(separator: ", ")]
        }
        importanceLines = entry.score.map(format.scoreLines) ?? []
    }

    /// The copy times and the count of older copies.
    var historyLines: [String] {
        copies.map { "• \($0.time)" } + (olderLine.map { [$0] } ?? [])
    }

    /// The place of every copy that has one.
    var sourceLines: [String] {
        copies.filter { !$0.place.isEmpty }.map { "• \($0.place)" }
    }

    /// The non-empty sections: copy facts, times and entities; places; the score.
    var sections: [(section: DetailSection, lines: [String])] {
        let all: [(section: DetailSection, lines: [String])] = [
            (.history, copyLines + historyLines + recognisedLines),
            (.source, sourceLines),
            (.importance, importanceLines),
        ]
        return all.filter { !$0.lines.isEmpty }
    }

    /// Time and place of each copy on one line, as the text block showed them.
    var occurrenceLines: [String] {
        copies.map { "• \($0.time)" + ($0.place.isEmpty ? "" : " · \($0.place)") }
    }
}

/// How the detail sections are arranged for the width the pane has.
enum DetailInfoLayout {
    /// The narrowest a section may get before the sections are stacked instead of set side by side.
    static let minimumColumnWidth: CGFloat = 220

    /// The number of columns that fit `sectionCount` sections into `width`, at least one.
    static func columnCount(
        forWidth width: CGFloat, sectionCount: Int, spacing: CGFloat = AreaSpacing.section
    ) -> Int {
        guard sectionCount > 1, width > 0 else { return 1 }
        let fitting = Int((width + spacing) / (minimumColumnWidth + spacing))
        return min(max(fitting, 1), sectionCount)
    }
}
