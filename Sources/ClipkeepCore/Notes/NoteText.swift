/// Plain-text building blocks for checklists and tables in a note. The window applies them to the
/// text view; keeping the text rules here makes them testable without AppKit.
public enum NoteText {
    public static let uncheckedMarker = "☐ "
    public static let checkedMarker = "☑ "

    /// Toggles the tick of a checklist line: `☐ x` becomes `☑ x` and back. Any other line is
    /// returned unchanged.
    public static func togglingTick(_ line: String) -> String {
        switch checklistState(of: line) {
        case .some(false): checkedMarker + line.dropFirst(uncheckedMarker.count)
        case .some(true): uncheckedMarker + line.dropFirst(checkedMarker.count)
        case .none: line
        }
    }

    /// Whether the line is a checklist line, and if so whether it is ticked.
    public static func checklistState(of line: String) -> Bool? {
        if line.hasPrefix(uncheckedMarker) { return false }
        if line.hasPrefix(checkedMarker) { return true }
        return nil
    }

    /// Makes the lines checklist lines, or turns checklist lines back into plain text. All lines
    /// follow the first one, so a mixed selection does not flip around.
    public static func switchingChecklist(_ lines: [String]) -> [String] {
        guard let first = lines.first else { return lines }
        let makeChecklist = checklistState(of: first) == nil
        return lines.map { line in
            let isChecklist = checklistState(of: line) != nil
            if makeChecklist { return isChecklist ? line : uncheckedMarker + line }
            return isChecklist ? String(line.dropFirst(uncheckedMarker.count)) : line
        }
    }

    public static let bulletMarker = "• "

    /// Makes the lines bullet lines, or removes the bullets again; all lines follow the first.
    public static func switchingBullets(_ lines: [String]) -> [String] {
        guard let first = lines.first else { return lines }
        let makeBullets = !first.hasPrefix(bulletMarker)
        return lines.map { line in
            let hasBullet = line.hasPrefix(bulletMarker)
            if makeBullets { return hasBullet ? line : bulletMarker + line }
            return hasBullet ? String(line.dropFirst(bulletMarker.count)) : line
        }
    }

    /// What pressing Return at the end of a list line does.
    public enum ListContinuation: Equatable {
        /// Not a list line: a plain line break.
        case none
        /// Start the next line with this marker (a ticked item continues as an open one).
        case marker(String)
        /// The line holds only a marker: remove it and end the list.
        case endList
    }

    public static func continuation(afterLine line: String) -> ListContinuation {
        let markers = [uncheckedMarker, checkedMarker, bulletMarker]
        guard let marker = markers.first(where: line.hasPrefix) else { return .none }
        let rest = line.dropFirst(marker.count)
        if rest.allSatisfy(\.isWhitespace) { return .endList }
        return .marker(marker == checkedMarker ? uncheckedMarker : marker)
    }

    /// A tab-separated block of empty cells; the window gives it tab stops, so it reads as a
    /// table. The first row holds the headings.
    public static func tableBlock(rows: Int, columns: Int) -> String {
        let safeRows = min(max(rows, 1), 50)
        let safeColumns = min(max(columns, 1), 12)
        let heading = (1...safeColumns).map { "Spalte \($0)" }.joined(separator: "\t")
        let empty = String(repeating: "\t", count: safeColumns - 1)
        return ([heading] + Array(repeating: empty, count: safeRows - 1)).joined(separator: "\n")
            + "\n"
    }
}
