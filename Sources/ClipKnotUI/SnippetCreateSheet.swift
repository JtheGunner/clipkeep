import ClipKnotCore
import SwiftUI

/// The sheet for adding a snippet by hand: text, language and comment. The language follows the
/// filter's guess while the user types, until they pick one.
struct SnippetCreateSheet: View {
    let model: SnippetsModel

    @State private var text = ""
    @State private var language = SnippetLanguage.shell
    @State private var languageChosenByUser = false
    @State private var comment = ""
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Snippet hinzufügen").font(.headline)
            Text("Text").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
                .frame(minHeight: 180)
                .accessibilityLabel("Text")
            if let status = SnippetValidator.check(text, language: language).statusText {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Picker(
                "Sprache",
                selection: Binding(
                    get: { language },
                    set: {
                        language = $0
                        languageChosenByUser = true
                    })
            ) {
                ForEach(SnippetLanguage.allCases, id: \.self) {
                    Text(SnippetsModel.languageName($0)).tag($0)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            Text("Kommentar").font(.caption).foregroundStyle(.secondary)
            TextField("Kommentar hinzufügen", text: $comment)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Kommentar")
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                // Plain Return belongs to the multiline text; the shortcut is Command-Return.
                Button("Speichern", action: save)
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onChange(of: text) {
            problem = nil
            if !languageChosenByUser { language = model.guessLanguage(text) }
        }
    }

    private func save() {
        if let refusal = model.create(text: text, language: language, comment: comment) {
            problem = refusal
        } else {
            dismiss()
        }
    }
}
