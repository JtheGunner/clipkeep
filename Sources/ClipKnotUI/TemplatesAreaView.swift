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
            AreaToolbar(
                search: AreaToolbarSearch(
                    text: $model.searchText, prompt: "Templates durchsuchen"),
                help: HelpTexts.templatesHelp,
                actions: {
                    Button("Neues Template", systemImage: "plus") { model.startNew() }
                }
            )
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
            items: model.visibleTemplates, id: \.id,
            selection: Binding(get: { model.editingID }, set: { model.selectFromList($0) }),
            onDelete: askToDeleteSelected,
            empty: .searched(
                total: model.templates.count, visible: model.visibleTemplates.count,
                usual: .templates)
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

    /// The Delete key: asks about the edited template, if there is one and it is not hidden by
    /// the search.
    private func askToDeleteSelected() {
        pendingDeletion = model.editingVisibleTemplate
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
