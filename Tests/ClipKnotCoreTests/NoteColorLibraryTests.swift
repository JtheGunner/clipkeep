import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct NoteColorLibraryTests {
    private func makeDefaults() -> UserDefaults {
        let name = "NoteColorLibraryTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func aNewLibraryIsEmpty() {
        let library = NoteColorLibrary(defaults: makeDefaults())
        #expect(library.colors.isEmpty)
        #expect(library.canAdd)
    }

    @Test func addedColoursGetIncreasingIdsInTheCustomRange() {
        var library = NoteColorLibrary(defaults: makeDefaults())
        let first = library.add(name: "Orange", red: 1, green: 0.8, blue: 0.5)
        let second = library.add(name: "Mint", red: 0.7, green: 1, blue: 0.9)
        #expect(first?.id == 1000)
        #expect(second?.id == 1001)
        #expect(first?.noteColor.isCustom == true)
    }

    @Test func coloursAndTheirIdsSurviveARestart() {
        let defaults = makeDefaults()
        var library = NoteColorLibrary(defaults: defaults)
        library.add(name: "Orange", red: 1, green: 0.8, blue: 0.5)
        library.save(to: defaults)

        let restored = NoteColorLibrary(defaults: defaults)

        #expect(restored.colors.map(\.name) == ["Orange"])
        #expect(restored.colors.first?.id == 1000)
    }

    @Test func aDeletedIdIsNeverReused() {
        let defaults = makeDefaults()
        var library = NoteColorLibrary(defaults: defaults)
        library.add(name: "A", red: 1, green: 1, blue: 1)
        library.remove(id: 1000)
        library.save(to: defaults)

        var restored = NoteColorLibrary(defaults: defaults)
        let next = restored.add(name: "B", red: 1, green: 1, blue: 1)

        #expect(restored.colors.map(\.name) == ["B"])
        #expect(next?.id == 1001)
    }

    @Test func removingAnUnknownIdChangesNothing() {
        var library = NoteColorLibrary(defaults: makeDefaults())
        library.add(name: "A", red: 1, green: 1, blue: 1)
        library.remove(id: 5)
        #expect(library.colors.count == 1)
    }

    @Test func theLimitStopsFurtherColours() {
        var library = NoteColorLibrary(defaults: makeDefaults())
        for index in 0..<NoteColorLibrary.limit {
            #expect(library.add(name: "C\(index)", red: 1, green: 1, blue: 1) != nil)
        }
        #expect(!library.canAdd)
        #expect(library.add(name: "Extra", red: 1, green: 1, blue: 1) == nil)
        #expect(library.colors.count == NoteColorLibrary.limit)
    }

    @Test func namesAreTrimmedAndShortened() {
        var library = NoteColorLibrary(defaults: makeDefaults())
        library.add(name: "  Orange \n", red: 1, green: 1, blue: 1)
        library.add(name: String(repeating: "x", count: 100), red: 1, green: 1, blue: 1)
        #expect(library.colors[0].name == "Orange")
        #expect(library.colors[1].name.count == NoteColorLibrary.maximumNameLength)
    }

    @Test func componentsAreKeptInsideZeroAndOne() {
        var library = NoteColorLibrary(defaults: makeDefaults())
        let color = library.add(name: "X", red: 2, green: -1, blue: .nan)
        #expect(color?.red == 1)
        #expect(color?.green == 0)
        #expect(color?.blue == 0)
    }

    @Test func updateChangesNameAndColourOfOneEntry() {
        var library = NoteColorLibrary(defaults: makeDefaults())
        library.add(name: "A", red: 1, green: 1, blue: 1)
        library.add(name: "B", red: 0, green: 0, blue: 0)
        library.update(id: 1001, name: "Neu", red: 0.5)
        #expect(library.colors[0].name == "A")
        #expect(library.colors[1].name == "Neu")
        #expect(library.colors[1].red == 0.5)
        #expect(library.colors[1].blue == 0)
    }

    @Test func renamingKeepsASpaceTypedAtTheEnd() {
        var library = NoteColorLibrary(defaults: makeDefaults())
        library.add(name: "A", red: 1, green: 1, blue: 1)
        library.update(id: 1000, name: "Mein ")
        #expect(library.colors[0].name == "Mein ")
        library.update(id: 1000, name: "Mein Blau")
        #expect(library.colors[0].name == "Mein Blau")
        library.update(id: 1000, name: String(repeating: "x", count: 100))
        #expect(library.colors[0].name.count == NoteColorLibrary.maximumNameLength)
    }

    @Test func aLookupFindsOnlyKnownCustomColours() {
        var library = NoteColorLibrary(defaults: makeDefaults())
        library.add(name: "A", red: 1, green: 1, blue: 1)
        #expect(library.color(for: NoteColor(rawValue: 1000))?.name == "A")
        #expect(library.color(for: NoteColor(rawValue: 1001)) == nil)
        #expect(library.color(for: .yellow) == nil)
    }

    @Test func aDamagedStoredValueGivesAnEmptyLibrary() {
        let defaults = makeDefaults()
        defaults.set(Data("not json".utf8), forKey: "noteCustomColors")
        #expect(NoteColorLibrary(defaults: defaults).colors.isEmpty)
    }

    @Test func darkPaperHasPoorContrastWithTheNoteText() {
        let light = CustomNoteColor(id: 1000, name: "L", red: 1, green: 0.95, blue: 0.64)
        let dark = CustomNoteColor(id: 1001, name: "D", red: 0.1, green: 0.1, blue: 0.3)
        #expect(light.contrastWithNoteText >= NoteColorLibrary.readableContrast)
        #expect(dark.contrastWithNoteText < NoteColorLibrary.readableContrast)
    }
}
