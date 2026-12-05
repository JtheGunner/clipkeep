import AppKit
import SwiftUI

/// The rich text editor of a note. SwiftUI has no rich text editor on macOS 14, so the text view
/// is AppKit's; everything around it is SwiftUI.
struct NoteEditorView: NSViewRepresentable {
    let model: NoteEditorModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NoteTextView()
        textView.isRichText = true
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textColor = .black
        textView.insertionPointColor = .black
        textView.font = NoteTextEditing.baseFont
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.setAccessibilityLabel("Notiztext")
        // Loaded before the delegate is set, so loading is not an edit.
        textView.textStorage?.setAttributedString(model.loadedText())
        textView.typingAttributes = NoteTextEditing.baseAttributes
        textView.delegate = context.coordinator
        model.textView = textView

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        guard let textView = nsView.documentView as? NSTextView else { return }
        coordinator.model.textViewWillGoAway(textView)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: NoteEditorModel

        init(model: NoteEditorModel) {
            self.model = model
        }

        func textDidChange(_ notification: Notification) {
            model.contentChanged()
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            return NoteTextEditing.handleNewline(in: textView)
        }
    }
}
