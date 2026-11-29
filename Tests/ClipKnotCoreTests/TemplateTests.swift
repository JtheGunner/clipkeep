import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct TemplateParserTests {
    private func render(_ template: String, _ values: [String: String]) -> String {
        TemplateParser.render(template, values: values)
    }

    // MARK: - Fields

    @Test func plainNamesAreFreeTextFields() {
        #expect(
            TemplateParser.fields(of: "Hallo {{name}}, {{ city }}!") == [
                TemplateField(name: "name", kind: .text),
                TemplateField(name: "city", kind: .text),
            ])
    }

    @Test func everyVariableKindIsRecognised() {
        let template =
            "{{a:text}} {{b:date}} {{c:clipboard}} {{d:choice:rot|grün | blau}} {{date}} {{clipboard}}"
        #expect(
            TemplateParser.fields(of: template) == [
                TemplateField(name: "a", kind: .text),
                TemplateField(name: "b", kind: .date),
                TemplateField(name: "c", kind: .clipboard),
                TemplateField(name: "d", kind: .choice(["rot", "grün", "blau"])),
                TemplateField(name: "date", kind: .date),
                TemplateField(name: "clipboard", kind: .clipboard),
            ])
    }

    @Test func aNameUsedTwiceIsAskedOnceAndFilledEverywhere() {
        let template = "{{n}} und {{n}} und {{n:date}}"
        #expect(TemplateParser.fields(of: template) == [TemplateField(name: "n", kind: .text)])
        #expect(render(template, ["n": "X"]) == "X und X und X")
    }

    // MARK: - Rendering

    @Test func valuesReplaceTheirFields() {
        #expect(
            render("Liebe {{name}}, am {{date}}", ["name": "Anna", "date": "01.02.2026"])
                == "Liebe Anna, am 01.02.2026")
    }

    @Test func aMissingVariableStaysAsWritten() {
        #expect(render("a {{x}} b {{y:date}}", ["x": "1"]) == "a 1 b {{y:date}}")
    }

    @Test func aTemplateWithoutFieldsIsUnchanged() {
        #expect(render("no fields\nat all", [:]) == "no fields\nat all")
        #expect(TemplateParser.fields(of: "no fields").isEmpty)
    }

    @Test func aValueIsNeverParsedAgain() {
        #expect(render("{{a}} {{b}}", ["a": "{{b}}", "b": "B"]) == "{{b}} B")
    }

    @Test func anEmptyValueFillsTheField() {
        #expect(render("[{{a}}]", ["a": ""]) == "[]")
    }

    // MARK: - Edge cases

    @Test func nestedBracesKeepTheOuterOnesLiteral() {
        #expect(render("{{{name}}}", ["name": "x"]) == "{x}")
        #expect(render("{{{{name}}}}", ["name": "x"]) == "{{x}}")
        #expect(render("{ {{name}} }", ["name": "x"]) == "{ x }")
    }

    @Test func aFieldInsideAFieldIsTheInnerOne() {
        #expect(TemplateParser.fields(of: "{{a{{b}}c}}") == [TemplateField(name: "b", kind: .text)])
        #expect(render("{{a{{b}}c}}", ["b": "X"]) == "{{aXc}}")
    }

    @Test(arguments: [
        "{{", "}}", "{{name", "name}}", "{{}}", "{{ }}", "{{:date}}", "{{n:unknown}}",
        "{{n:choice}}", "{{n:choice:}}", "{{n:choice:a||b}}", "{{n:date:x}}", "{ {name} }",
        "{{a}", "{a}}", "{{|}}",
    ])
    func malformedFieldsStayLiteral(template: String) {
        #expect(TemplateParser.fields(of: template).isEmpty)
        #expect(render(template, ["a": "X", "n": "X", "": "X"]) == template)
    }

    @Test func anUnclosedFieldDoesNotHideALaterOne() {
        #expect(render("{{ oops {{name}}", ["name": "x"]) == "{{ oops x")
    }

    @Test func multilineAndUnicodeTemplatesRender() {
        #expect(
            render("Grüße 👋\n{{name}}\r\nTschüss", ["name": "Zoë"]) == "Grüße 👋\nZoë\r\nTschüss")
    }

    @Test func theDateIsWrittenAsDayMonthYear() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .gmt
        let date = calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 12))!
        #expect(TemplateDateFormat.string(from: date, calendar: calendar) == "07.03.2026")
    }
}

@Suite struct TemplateStoreTests {
    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: TemplateStore

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = TemplateStore(database: database)
        }
    }

    @Test func aTemplateCanBeAddedChangedAndDeleted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let added = try fixture.store.add(name: "  Gruss  ", body: "Hallo {{name}}")
        #expect(added.name == "Gruss")
        #expect(added.fields == [TemplateField(name: "name", kind: .text)])

        let changed = try fixture.store.update(id: added.id, name: "Gruss 2", body: "Hi {{n}}")
        #expect(try fixture.store.get(id: added.id) == changed)
        #expect(changed.body == "Hi {{n}}")

        #expect(try fixture.store.delete(id: added.id))
        #expect(try fixture.store.get(id: added.id) == nil)
        #expect(try fixture.store.delete(id: added.id) == false)
    }

    @Test func invalidInputIsRefused() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        #expect(throws: TemplateError.emptyName) { try fixture.store.add(name: " ", body: "x") }
        #expect(throws: TemplateError.emptyBody) { try fixture.store.add(name: "n", body: " \n") }
        #expect(throws: TemplateError.nameTooLong) {
            try fixture.store.add(
                name: String(repeating: "n", count: TemplateStore.maximumNameLength + 1), body: "x")
        }
        #expect(throws: TemplateError.bodyTooLong) {
            try fixture.store.add(
                name: "n", body: String(repeating: "b", count: TemplateStore.maximumBodyLength + 1))
        }
        #expect(throws: TemplateError.notFound) {
            try fixture.store.update(id: 99, name: "n", body: "x")
        }
    }

    @Test func listingIsByNameAndSearchFindsNameAndBodyIgnoringCase() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try fixture.store.add(name: "Zebra", body: "stripes")
        try fixture.store.add(name: "apfel", body: "Gruß an {{Name}}")
        try fixture.store.add(name: "Mail", body: "zebra mentioned")
        #expect(try fixture.store.list().map(\.name) == ["apfel", "Mail", "Zebra"])
        #expect(try fixture.store.search("ZEBRA").map(\.name) == ["Zebra", "Mail"])
        #expect(try fixture.store.search("gruß").map(\.name) == ["apfel"])
        #expect(try fixture.store.search("  ").count == 3)
        #expect(try fixture.store.search("nothing").isEmpty)
    }

    @Test func aTemplateWithAKeyValueShapeIsStoredAsWrittenAndNeverEntersTheClipboard() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let body = "password: {{password}}\napi_key: {{api_key}}"
        let added = try fixture.store.add(name: "Login", body: body)
        #expect(added.body == body)
        let counts = try fixture.database.read { connection in
            try ["contents", "snippets", "copy_events"].map {
                try connection.query("SELECT count(*) FROM \($0)") { $0.int(0) }[0]
            }
        }
        #expect(counts == [0, 0, 0])
    }

    @Test func paletteRowsListTemplatesWithTheirFieldCount() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let added = try fixture.store.add(name: "Gruss", body: "{{a}} {{b}} {{a}}")
        try fixture.store.add(name: "Plain", body: "text")
        let rows = try TemplatePaletteSearch(store: fixture.store).rows(for: "", now: Date())
        #expect(rows.map(\.title) == ["Gruss", "Plain"])
        #expect(rows[0].contentID == added.id)
        #expect(rows[0].text == "{{a}} {{b}} {{a}}")
        #expect(rows[0].subtitle == "Template · 2 Felder")
        #expect(rows[1].subtitle == "Template")
        let found = try TemplatePaletteSearch(store: fixture.store).rows(for: "plain", now: Date())
        #expect(found.map(\.title) == ["Plain"])
    }
}
