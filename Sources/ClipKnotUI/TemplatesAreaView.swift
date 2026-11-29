import ClipKnotCore
import SwiftUI

/// The templates area: the stored templates on the left, the selected one on the right.
struct TemplatesAreaView: View {
    @Bindable var model: TemplatesModel
    /// The template the open confirmation is about; nil while no deletion is asked.
    @State private var pendingDeletion: Template?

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
                HelpButton(text: HelpTexts.templatesHelp)
                Button("Neues Template", systemImage: "plus") { model.startNew() }
            }
        }
        .confirmationDialog(
            "Template löschen?",
            isPresented: Binding(
                get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible, presenting: pendingDeletion
        ) { template in
            Button("Löschen", role: .destructive) { model.delete(id: template.id) }
            Button("Abbrechen", role: .cancel) {}
        } message: { template in
            Text("„\(template.name)“ wird unwiderruflich gelöscht.")
        }
        .task { model.reload() }
    }

    private var list: some View {
        AreaList(
            items: model.templates, id: \.id,
            selection: Binding(get: { model.editingID }, set: { model.select($0) }),
            onDelete: askToDeleteSelected,
            empty: .templates
        ) { template in
            AreaListRowContent(leading: .symbol("doc.text"), title: template.name)
        } rowActions: { template in
            EntryRowButton(title: "Löschen …", systemImage: "trash", role: .destructive) {
                pendingDeletion = template
            }
        } menu: { template in
            // Asks about the clicked row without selecting it, which would drop unsaved edits.
            EntryDeleteMenuButton {
                pendingDeletion = template
            }
        }
    }

    /// The Delete key: asks about the selected template, if there is one.
    private func askToDeleteSelected() {
        pendingDeletion = model.templates.first { $0.id == model.editingID }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(HelpTexts.templates)
                .font(AreaFont.detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            InputField(text: $model.name, prompt: "Name")
            InputTextArea(text: $model.body, accessibilityTitle: "Text")
            Text(HelpTexts.templateFields)
                .font(AreaFont.detail)
                .foregroundStyle(.secondary)
            HStack {
                if let message = model.message {
                    ToneLabel(tone: .failure, text: message)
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
