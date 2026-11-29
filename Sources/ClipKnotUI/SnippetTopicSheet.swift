import ClipKnotCore
import SwiftUI

/// The sheet of the context menu entry "Thema festlegen …": a text field with the topics in use
/// as suggestions, and a way back to the topic read from the text.
struct SnippetTopicSheet: View {
    let model: SnippetsModel
    let snippet: Snippet

    @State private var draft = ""
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Thema festlegen").font(AreaFont.heading)
            Text(
                "Das Thema ordnet das Snippet in der Liste und im Filter ein. Ohne eigenes Thema gilt das aus dem Text gelesene."
            )
            .font(AreaFont.note)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                InputField(
                    text: $draft,
                    prompt: snippetAutomaticTopicPrompt(model.derivedTopic(of: snippet))
                )
                .onSubmit { save() }
                SnippetTopicSuggestionMenu(suggestions: model.topicSuggestions) { draft = $0 }
            }
            if let problem {
                ToneLabel(tone: .failure, text: problem)
            }
            HStack {
                Button("Automatisch") { draft = "" }
                    .disabled(draft.isEmpty)
                    .help("Das Feld leeren, damit wieder das Thema aus dem Text gilt")
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Speichern") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { draft = snippet.topicOverride ?? "" }
        .onChange(of: draft) { problem = nil }
    }

    private func save() {
        if let refusal = model.setTopic(SnippetTopic.normalised(draft), ofSnippet: snippet.id) {
            problem = refusal
        } else {
            dismiss()
        }
    }
}
