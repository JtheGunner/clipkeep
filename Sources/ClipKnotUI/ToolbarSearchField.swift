import SwiftUI

/// The search entry of an `AreaToolbar`: a button that opens a popover with the search field.
///
/// A custom text field has no menu representation, so it vanished in the toolbar's overflow menu
/// while still holding the focus. A titled button becomes a normal menu entry there, and its
/// popover shows the field in both cases. The symbol is filled while a search term is active, so
/// the term stays recognisable with the field hidden.
struct ToolbarSearchField: View {
    @Binding var text: String
    let prompt: String
    @State private var isPresented = false
    @FocusState private var isFocused: Bool

    /// Symbol of the toolbar button: filled while a search term is active.
    static func symbolName(for text: String) -> String {
        text.isEmpty ? "magnifyingglass" : "magnifyingglass.circle.fill"
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Label("Suchen", systemImage: Self.symbolName(for: text))
        }
        .help(text.isEmpty ? prompt : "\(prompt): \(text)")
        // ⌘F opens the field like it does for the system search field.
        .keyboardShortcut("f")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            InputField(
                text: $text, prompt: prompt, systemImage: "magnifyingglass",
                showsClearButton: true, clearTitle: "Suche löschen", focus: $isFocused
            )
            .frame(width: 240)
            .padding(10)
            .onAppear { isFocused = true }
            .onSubmit { isPresented = false }
        }
    }
}
