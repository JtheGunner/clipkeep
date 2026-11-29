import ClipKnotCore
import SwiftUI

/// The templates area: the stored templates on the left, the selected one on the right.
struct TemplatesAreaView: View {
    @Bindable var model: TemplatesModel
    @State private var confirmsDeletion = false

    var body: some View {
        AreaColumns(area: "templates", isEmpty: false) {
            EmptyView()
        } list: {
            list
        } detail: {
            editor
        }
        .toolbar {
            ToolbarItemGroup {
                Button("Neues Template", systemImage: "plus") { model.startNew() }
                Button("Löschen", systemImage: "trash") { confirmsDeletion = true }
                    .disabled(!model.canDelete)
            }
        }
        .confirmationDialog(
            "Template löschen?", isPresented: $confirmsDeletion, titleVisibility: .visible
        ) {
            Button("Löschen", role: .destructive) { model.delete() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("„\(model.name)“ wird unwiderruflich gelöscht.")
        }
        .task { model.reload() }
    }

    private var list: some View {
        List(
            selection: Binding(get: { model.editingID }, set: { model.select($0) })
        ) {
            ForEach(model.templates, id: \.id) { template in
                Text(template.name)
                    .lineLimit(1)
                    .tag(template.id)
                    .contextMenu {
                        // The menu acts on the clicked row, which may not be the selected one.
                        EntryDeleteMenuButton {
                            model.select(template.id)
                            confirmsDeletion = true
                        }
                    }
            }
        }
        .overlay {
            if model.templates.isEmpty {
                ContentUnavailableView(
                    "Keine Templates", systemImage: "doc.text",
                    description: Text("Lege rechts das erste Template an."))
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(HelpTexts.templates)
                .font(AreaFont.detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Name", text: $model.name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Name")
            TextEditor(text: $model.body)
                .font(AreaFont.code)
                .scrollContentBackground(.hidden)
                .padding(4)
                .areaCard()
                .accessibilityLabel("Text")
            Text(HelpTexts.templateFields)
                .font(AreaFont.detail)
                .foregroundStyle(.secondary)
            HStack {
                if let message = model.message {
                    Text(message)
                        .font(AreaFont.detail)
                        .foregroundStyle(.red)
                }
                Spacer()
                Button("Speichern") { model.save() }
                    .keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }
}
