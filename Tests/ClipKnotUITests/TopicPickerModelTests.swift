import Testing

@testable import ClipKnotUI

@Suite struct TopicPickerModelTests {
    private func model(_ names: [String]) -> TopicPickerModel {
        TopicPickerModel(options: names.map { TopicOption(name: $0, count: 1) })
    }

    @Test func searchOnlyAppearsForManyTopics() {
        #expect(!model(["a", "b"]).offersSearch)
        #expect(model(["a", "b", "c", "d", "e", "f", "g", "h"]).offersSearch)
    }

    @Test func searchIgnoresCaseAndDiacritics() {
        var picker = model(["Café", "Tabelle", "Server"])
        picker.searchText = "cafe"
        #expect(picker.visibleOptions.map(\.name) == ["Café"])
        picker.searchText = "  "
        #expect(picker.visibleOptions.count == 3)
    }

    @Test func allTopicsIsRowZeroAndTheDefaultChoice() {
        let picker = model(["a", "b"])
        #expect(picker.rowCount == 3)
        #expect(picker.highlightedTopic == nil)
    }

    @Test func arrowKeysStopAtBothEnds() {
        var picker = model(["a", "b"])
        picker.moveHighlight(by: -1)
        #expect(picker.highlightedRow == 0)
        picker.moveHighlight(by: 1)
        #expect(picker.highlightedTopic == "a")
        picker.moveHighlight(by: 5)
        #expect(picker.highlightedTopic == "b")
    }

    @Test func searchingHighlightsTheFirstMatch() {
        var picker = model(["alpha", "beta"])
        picker.searchText = "bet"
        picker.searchTextChanged()
        #expect(picker.highlightedTopic == "beta")
        picker.searchText = "zzz"
        picker.searchTextChanged()
        #expect(picker.highlightedTopic == nil)
        picker.searchText = ""
        picker.searchTextChanged()
        #expect(picker.highlightedRow == 0)
    }

    @Test func resetStartsOnTheCurrentSelection() {
        var picker = model(["a", "b"])
        picker.searchText = "x"
        picker.reset(selection: "b")
        #expect(picker.searchText.isEmpty)
        #expect(picker.highlightedTopic == "b")
        picker.reset(selection: nil)
        #expect(picker.highlightedTopic == nil)
    }

    @Test func listHeightIsCappedWithPlentyOfRoom() {
        let height = TopicPickerModel.maxListHeight(
            anchorBottom: 50, windowHeight: 1000, showsSearch: false)
        #expect(height == 280)
    }

    @Test func listHeightShrinksToTheRoomBelowTheButton() {
        // 400 - 200 - 8 margin - 34 chrome = 158
        let height = TopicPickerModel.maxListHeight(
            anchorBottom: 200, windowHeight: 400, showsSearch: false)
        #expect(height == 158)
    }

    @Test func searchFieldTakesRoomFromTheList() {
        let plain = TopicPickerModel.maxListHeight(
            anchorBottom: 200, windowHeight: 400, showsSearch: false)
        let searching = TopicPickerModel.maxListHeight(
            anchorBottom: 200, windowHeight: 400, showsSearch: true)
        #expect(plain - searching == 30)
    }

    @Test func listHeightNeverDropsBelowTheMinimum() {
        let height = TopicPickerModel.maxListHeight(
            anchorBottom: 390, windowHeight: 400, showsSearch: true)
        #expect(height == 60)
    }

    @Test func replacingOptionsKeepsSearchTextAndHighlight() {
        var picker = model(["alpha", "beta", "betamax"])
        picker.searchText = "bet"
        picker.searchTextChanged()
        picker.moveHighlight(by: 1)
        #expect(picker.highlightedTopic == "betamax")
        picker.replaceOptions(["gamma", "beta", "betamax"].map { TopicOption(name: $0, count: 2) })
        #expect(picker.searchText == "bet")
        #expect(picker.highlightedTopic == "betamax")
        #expect(picker.visibleOptions.count == 2)
    }

    @Test func replacingOptionsFallsBackWhenTheHighlightedTopicIsGone() {
        var picker = model(["a", "b"])
        picker.moveHighlight(by: 2)
        #expect(picker.highlightedTopic == "b")
        picker.replaceOptions([TopicOption(name: "a", count: 1)])
        #expect(picker.highlightedTopic == nil)
        #expect(picker.rowCount == 2)
    }
}
