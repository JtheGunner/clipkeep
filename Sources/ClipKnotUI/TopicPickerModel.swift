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

    private(set) var options: [TopicOption]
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

    /// Swaps in a changed topic list while the picker is open. The search text and the
    /// highlighted topic stay; if that topic is gone, the highlight falls back to "all topics".
    mutating func replaceOptions(_ newOptions: [TopicOption]) {
        let highlighted = highlightedTopic
        options = newOptions
        guard let highlighted,
            let index = visibleOptions.firstIndex(where: { $0.name == highlighted })
        else {
            highlightedRow = 0
            return
        }
        highlightedRow = index + 1
    }

    static let listHeightCap: CGFloat = 280
    static let minimumListHeight: CGFloat = 60
    /// Padding of the popover content plus the popover arrow.
    static let popoverChrome: CGFloat = 34
    /// Height of the search field plus its spacing to the list.
    static let searchFieldHeight: CGFloat = 30

    /// The tallest list that still fits inside the window. `anchorBottom` is the distance from
    /// the top of the window to the bottom edge of the button the picker hangs from.
    static func maxListHeight(
        anchorBottom: CGFloat, windowHeight: CGFloat, margin: CGFloat = 8,
        showsSearch: Bool
    ) -> CGFloat {
        let chrome = popoverChrome + (showsSearch ? searchFieldHeight : 0)
        let available = windowHeight - anchorBottom - margin - chrome
        return min(listHeightCap, max(minimumListHeight, available))
    }
}
