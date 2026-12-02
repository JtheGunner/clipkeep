import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite("Note colour palette")
struct NoteColorPaletteTests {
    private func makeDefaults() -> UserDefaults {
        let name = "NoteColorPaletteTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private let orange = NSColor(srgbRed: 1, green: 0.8, blue: 0.5, alpha: 1)

    @Test func theChoicesAreTheBuiltInColoursThenTheCustomOnes() throws {
        let palette = NoteColorPalette(defaults: makeDefaults())
        #expect(palette.choices == NoteColor.allCases)

        let added = try #require(palette.addColor(name: "Orange", paper: orange))

        #expect(palette.choices == NoteColor.allCases + [added.noteColor])
    }

    @Test func aCustomColourPaintsAndIsNamedAsTheUserChose() throws {
        let palette = NoteColorPalette(defaults: makeDefaults())
        let added = try #require(palette.addColor(name: "Orange", paper: orange))

        let paper = try #require(palette.paperColor(of: added.noteColor).usingColorSpace(.sRGB))

        #expect(abs(paper.greenComponent - 0.8) < 0.01)
        #expect(palette.displayName(of: added.noteColor) == "Orange")
    }

    @Test func aCustomColourWithoutANameIsCalledCustom() throws {
        let palette = NoteColorPalette(defaults: makeDefaults())
        let added = try #require(palette.addColor(name: "  ", paper: orange))
        #expect(palette.displayName(of: added.noteColor) == "Eigene Farbe")
    }

    @Test func builtInColoursKeepTheirNames() {
        let palette = NoteColorPalette(defaults: makeDefaults())
        #expect(palette.displayName(of: .yellow) == "Gelb")
        #expect(palette.displayName(of: .purple) == "Violett")
    }

    @Test func aDeletedColourShowsAsYellow() throws {
        let palette = NoteColorPalette(defaults: makeDefaults())
        let added = try #require(palette.addColor(name: "Orange", paper: orange))
        palette.removeColor(id: added.id)

        #expect(palette.paperColor(of: added.noteColor) == palette.paperColor(of: .yellow))
        #expect(palette.displayName(of: added.noteColor) == "Gelb")
        #expect(!palette.choices.contains(added.noteColor))
    }

    @Test func existingNotesKeepTheirBuiltInColour() {
        let palette = NoteColorPalette(defaults: makeDefaults())
        for color in NoteColor.allCases {
            #expect(palette.paperColor(of: color).alphaComponent == 1)
        }
        #expect(palette.paperColor(of: .green) != palette.paperColor(of: .blue))
    }

    @Test func coloursSurviveARestart() throws {
        let defaults = makeDefaults()
        let first = NoteColorPalette(defaults: defaults)
        let added = try #require(first.addColor(name: "Orange", paper: orange))

        let second = NoteColorPalette(defaults: defaults)

        #expect(second.choices.contains(added.noteColor))
        #expect(second.displayName(of: added.noteColor) == "Orange")
    }

    @Test func renamingAndRecolouringChangeTheSameEntry() throws {
        let palette = NoteColorPalette(defaults: makeDefaults())
        let added = try #require(palette.addColor(name: "Orange", paper: orange))

        palette.renameColor(id: added.id, to: "Aprikose")
        palette.recolor(id: added.id, to: .white)

        #expect(palette.displayName(of: added.noteColor) == "Aprikose")
        #expect(palette.customColors.count == 1)
        #expect(palette.customColors[0].red > 0.99)
    }

    @Test func noMoreColoursThanTheLimitCanBeAdded() {
        let palette = NoteColorPalette(defaults: makeDefaults())
        for _ in 0..<NoteColorLibrary.limit { palette.addColor(name: "x", paper: orange) }
        #expect(!palette.canAddColor)
        #expect(palette.addColor(name: "y", paper: orange) == nil)
    }
}
