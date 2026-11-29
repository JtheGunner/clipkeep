import SwiftUI

/// A search field for the toolbar whose width never changes: the system search field grows when
/// it gets the focus and pushes the other toolbar items aside.
struct ToolbarSearchField: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var isFocused: Bool

    var body: some View {
        InputField(
            text: $text, prompt: prompt, systemImage: "magnifyingglass",
            showsClearButton: true, clearTitle: "Suche löschen", focus: $isFocused
        )
        .frame(minWidth: 120, idealWidth: 200, maxWidth: 200)
        .background {
            // ⌘F reaches the field like it does for the system search field.
            Button("Suchen") { isFocused = true }
                .keyboardShortcut("f")
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}
