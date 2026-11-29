import AppKit
import ClipKnotCore
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct NoteTextEditingTests {
    private func makeView(_ text: String, selection: NSRange? = nil) -> NoteTextView {
        let view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        view.isRichText = true
        view.textStorage?.setAttributedString(
            NSAttributedString(string: text, attributes: NoteTextEditing.baseAttributes))
        view.setSelectedRange(selection ?? NSRange(location: (text as NSString).length, length: 0))
        return view
    }

    @Test func bulletsAreAddedToTheSelectedLinesAndRemovedAgain() {
        let view = makeView("eins\nzwei", selection: NSRange(location: 0, length: 9))
        NoteTextEditing.switchLines(in: view) { NoteText.switchingBullets($0) }
        #expect(view.string == "• eins\n• zwei")
        view.setSelectedRange(NSRange(location: 0, length: (view.string as NSString).length))
        NoteTextEditing.switchLines(in: view) { NoteText.switchingBullets($0) }
        #expect(view.string == "eins\nzwei")
    }

    @Test func aChecklistMarkerKeepsTheFormattingOfTheLine() {
        let view = makeView("eins")
        view.setSelectedRange(NSRange(location: 0, length: 4))
        NoteTextEditing.toggleTrait(.boldFontMask, in: view)
        NoteTextEditing.switchLines(in: view) { NoteText.switchingChecklist($0) }
        #expect(view.string == "☐ eins")
        let font = view.textStorage?.attribute(.font, at: 3, effectiveRange: nil) as? NSFont
        #expect(font.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true)
    }

    @Test func boldAppliesToTheSelectionAndTogglesBack() {
        let view = makeView("hallo welt", selection: NSRange(location: 0, length: 5))
        NoteTextEditing.toggleTrait(.boldFontMask, in: view)
        func isBold(at index: Int) -> Bool {
            let font = view.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont
            return font.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false
        }
        #expect(isBold(at: 0))
        #expect(!isBold(at: 7))
        NoteTextEditing.toggleTrait(.boldFontMask, in: view)
        #expect(!isBold(at: 0))
    }

    @Test func returnContinuesAChecklistAndEndsItOnAnEmptyItem() {
        let view = makeView("☐ eins")
        #expect(NoteTextEditing.handleNewline(in: view))
        #expect(view.string == "☐ eins\n☐ ")
        #expect(NoteTextEditing.handleNewline(in: view))
        #expect(view.string == "☐ eins\n")
    }

    @Test func returnInPlainTextIsLeftToTheTextView() {
        let view = makeView("nur Text")
        #expect(!NoteTextEditing.handleNewline(in: view))
        #expect(view.string == "nur Text")
    }

    @Test func aTableIsInsertedOnItsOwnLine() {
        let view = makeView("Titel")
        NoteTextEditing.insertTable(sizeIndex: 0, in: view)
        #expect(view.string.hasPrefix("Titel\n"))
        #expect(view.string.contains("\t"))
        #expect(view.string.filter { $0 == "\n" }.count >= 3)
    }

    @Test func anUnknownTableSizeChangesNothing() {
        let view = makeView("Titel")
        NoteTextEditing.insertTable(sizeIndex: 99, in: view)
        #expect(view.string == "Titel")
    }

    @Test func clickingTheBoxTicksTheLine() {
        let view = makeView("☐ eins\n☐ zwei")
        #expect(view.toggleTick(atInsertionIndex: 0))
        #expect(view.string == "☑ eins\n☐ zwei")
        #expect(view.toggleTick(atInsertionIndex: 8))
        #expect(view.string == "☑ eins\n☑ zwei")
    }

    @Test func clickingTheTextOfALineOrAPlainLineTicksNothing() {
        let view = makeView("☐ eins\nnur Text")
        #expect(!view.toggleTick(atInsertionIndex: 4))
        #expect(!view.toggleTick(atInsertionIndex: 8))
        #expect(view.string == "☐ eins\nnur Text")
    }
}
