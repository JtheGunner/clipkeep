import ClipKnotCore
import SwiftUI

/// The entries of every language selection: the common languages first, then the others from A
/// to Z. Typing a name in the open menu jumps to it.
struct SnippetLanguageOptions<Option: View>: View {
    @ViewBuilder let option: (SnippetLanguage) -> Option

    var body: some View {
        ForEach(SnippetLanguage.common, id: \.self) { option($0) }
        Divider()
        ForEach(SnippetLanguage.others, id: \.self) { option($0) }
    }
}

/// A menu to choose the language of a snippet.
struct SnippetLanguagePicker: View {
    @Binding var selection: SnippetLanguage

    var body: some View {
        Picker("Sprache", selection: $selection) {
            SnippetLanguageOptions { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.menu)
        .fixedSize()
    }
}

/// Asks for the language of a snippet whose text does not show it.
struct SnippetLanguageSheet: View {
    let save: (SnippetLanguage) -> Void

    @State private var language = SnippetLanguage.shell
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sprache des Snippets").font(AreaFont.heading)
            Text("ClipKnot erkennt die Sprache dieses Eintrags nicht. Bitte wählen.")
                .font(AreaFont.detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SnippetLanguagePicker(selection: $language)
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Speichern") {
                    save(language)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}
