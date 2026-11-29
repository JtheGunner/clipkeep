import ClipKnotCore
import CoreGraphics

/// The details of an entry below its text, split into the sections the detail view shows.
struct DetailInfo: Equatable {
    /// Size, copy count, formatting and secret state.
    let copyLines: [String]
    /// One line per recorded copy with its time and place, and the count of older ones.
    let sourceLines: [String]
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

        var source = entry.occurrences.map { occurrence in
            let place = [occurrence.appName, occurrence.windowTitle, occurrence.url]
                .compactMap { $0 }.joined(separator: " · ")
            let time = format.dateTime(occurrence.copiedAt)
            return "• \(time)" + (place.isEmpty ? "" : " · \(place)")
        }
        if entry.occurrenceCount > entry.occurrences.count {
            source.append("• … und \(entry.occurrenceCount - entry.occurrences.count) ältere")
        }
        sourceLines = source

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
