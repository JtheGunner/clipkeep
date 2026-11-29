import ClipKnotCore
import SwiftUI

/// A small sheet that asks which topic to use, for merging a topic or moving a session.
struct TopicChoiceSheet: View {
    let title: String
    let detail: String
    let confirmTitle: String
    let choices: [TopicSummary]
    let confirm: (Int64) -> Void

    @State private var selection: Int64?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let format = ClipboardFormat()
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(AreaFont.heading)
            Text(detail)
                .font(AreaFont.note)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker("Thema", selection: $selection) {
                ForEach(choices, id: \.id) {
                    Text("\($0.label) – \(format.topicSubtitle($0))").tag(Int64?.some($0.id))
                }
            }
            .labelsHidden()
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(confirmTitle) {
                    if let selection { confirm(selection) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { selection = choices.first?.id }
    }
}
