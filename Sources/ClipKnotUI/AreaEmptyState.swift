import SwiftUI

/// An empty state in the style of every area: a symbol, a title and one line of help.
struct AreaEmptyState: View, Equatable {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(description))
    }

    /// The notes area; also tells when the notes could not be read.
    static func notes(loadFailed: Bool) -> AreaEmptyState {
        AreaEmptyState(
            title: loadFailed ? "Notizen nicht lesbar" : "Keine Notizen", systemImage: "note.text",
            description: loadFailed
                ? "Die Notizen konnten nicht geladen werden."
                : "Lege oben eine Notiz an oder drücke ⌃⌥K.")
    }

    static let pasteboards = AreaEmptyState(
        title: "Keine Pasteboards", systemImage: "rectangle.stack",
        description: "Lege oben ein Pasteboard an.")

    /// A search that hides every item of a list that is not empty.
    static let noResults = AreaEmptyState(
        title: "Keine Treffer", systemImage: "magnifyingglass",
        description: "Ändere oder lösche den Suchbegriff.")

    /// The state of a searched list: no results when items exist but the search hides all of
    /// them, else the usual state of the area.
    static func searched(total: Int, visible: Int, usual: AreaEmptyState) -> AreaEmptyState {
        total > 0 && visible == 0 ? .noResults : usual
    }

    static let clipboard = AreaEmptyState(
        title: "Keine Einträge", systemImage: "tray",
        description: "Kopiere etwas, dann erscheint es hier.")

    static let pasteboardEntries = AreaEmptyState(
        title: "Keine Einträge", systemImage: "tray",
        description: "Füge Einträge in der Zwischenablage über „Pasteboard“ hinzu.")

    static let templates = AreaEmptyState(
        title: "Keine Templates", systemImage: "doc.text",
        description: "Lege oben das erste Template an.")
}
