import Foundation

/// One selectable topic with the number of entries it covers.
struct TopicOption: Equatable {
    let name: String
    let count: Int
}

/// Filtering, highlighting and choosing for the searchable topic picker. The first row is
/// always "all topics" (selection `nil`); it stays visible while searching.
struct TopicPickerModel {
    /// From this many topics on, the picker offers a search field.
    static let searchThreshold = 8

    let options: [TopicOption]
    var searchText = ""
    private(set) var highlightedRow = 0

    init(options: [TopicOption]) {
        self.options = options
    }

    var offersSearch: Bool { options.count >= Self.searchThreshold }

    /// The topics matching the search text, ignoring case and diacritics.
    var visibleOptions: [TopicOption] {
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return options }
        return options.filter {
            $0.name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// Row 0 is "all topics", the topics follow.
    var rowCount: Int { visibleOptions.count + 1 }

    /// Moves the highlight by `delta` rows and stops at both ends.
    mutating func moveHighlight(by delta: Int) {
        highlightedRow = min(max(highlightedRow + delta, 0), rowCount - 1)
    }

    /// Puts the highlight on the first match while searching, otherwise on "all topics".
    mutating func searchTextChanged() {
        highlightedRow = searchText.isEmpty || visibleOptions.isEmpty ? 0 : 1
    }

    /// The topic under the highlight; `nil` means "all topics".
    var highlightedTopic: String? {
        guard highlightedRow > 0, highlightedRow <= visibleOptions.count else { return nil }
        return visibleOptions[highlightedRow - 1].name
    }

    /// Starts on the current selection so the keyboard continues from there.
    mutating func reset(selection: String?) {
        searchText = ""
        let index = selection.flatMap { name in options.firstIndex { $0.name == name } }
        highlightedRow = index.map { $0 + 1 } ?? 0
    }
}
