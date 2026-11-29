import SwiftUI

/// A small sheet that asks for one line of text. `confirm` returns whether the text was
/// accepted; the sheet closes only then, otherwise it shows `problem`.
struct TextInputSheet: View {
    let title: String
    let detail: String
    let confirmTitle: String
    let problem: String?
    let confirm: (String) -> Bool

    @State private var text: String
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    init(
        title: String, detail: String, confirmTitle: String, initialText: String = "",
        problem: String?, confirm: @escaping (String) -> Bool
    ) {
        self.title = title
        self.detail = detail
        self.confirmTitle = confirmTitle
        self.problem = problem
        self.confirm = confirm
        _text = State(initialValue: initialText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(AreaFont.heading)
            Text(detail)
                .font(AreaFont.note)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onSubmit(submit)
            if let problem {
                Text(problem)
                    .font(AreaFont.detail)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(confirmTitle, action: submit)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear { isFocused = true }
    }

    private func submit() {
        if confirm(text) { dismiss() }
    }
}
