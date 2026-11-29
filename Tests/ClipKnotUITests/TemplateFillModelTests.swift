import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct TemplateFillModelTests {
    @Test func textFieldsStartEmpty() {
        let model = TemplateFillModel(
            fields: [TemplateField(name: "name", kind: .text)], clipboard: "zwischen")
        #expect(model.result() == ["name": ""])
    }

    @Test func clipboardFieldsStartWithTheClipboardText() {
        let model = TemplateFillModel(
            fields: [TemplateField(name: "c", kind: .clipboard)], clipboard: "zwischen")
        #expect(model.result() == ["c": "zwischen"])
    }

    @Test func choiceFieldsStartWithTheFirstOption() {
        let model = TemplateFillModel(
            fields: [TemplateField(name: "d", kind: .choice(["rot", "grün"]))], clipboard: "")
        #expect(model.result() == ["d": "rot"])
    }

    @Test func dateFieldsFormatTheChosenDate() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let model = TemplateFillModel(
            fields: [TemplateField(name: "t", kind: .date)], clipboard: "", today: date)
        #expect(model.result() == ["t": TemplateDateFormat.string(from: date)])
    }

    @Test func editedValuesAreReturned() {
        let model = TemplateFillModel(
            fields: [
                TemplateField(name: "a", kind: .text),
                TemplateField(name: "b", kind: .choice(["x", "y"])),
            ], clipboard: "")
        model.entries[0].text = "hallo"
        model.entries[1].text = "y"
        #expect(model.result() == ["a": "hallo", "b": "y"])
    }

    @Test func repeatedFieldNamesKeepTheFirstValue() {
        let model = TemplateFillModel(
            fields: [
                TemplateField(name: "a", kind: .text), TemplateField(name: "a", kind: .text),
            ], clipboard: "")
        model.entries[0].text = "eins"
        model.entries[1].text = "zwei"
        #expect(model.result() == ["a": "eins"])
    }
}
