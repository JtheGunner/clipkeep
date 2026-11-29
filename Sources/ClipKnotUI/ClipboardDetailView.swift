import ClipKnotCore
import SwiftUI

/// The action buttons, the text of the shown entry and its details below.
struct ClipboardDetailView: View {
    @Bindable var model: ClipboardModel
    let onNewPasteboard: () -> Void
    let onExport: () -> Void
    @State private var asksAboutSnippetLanguage = false
    @State private var asksAboutNotSecret = false
    @State private var imageSize: PixelSize?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            buttons
            if let detail = model.detail, detail.preview != .none {
                EntryPreviewView(
                    thumbnail: { await model.thumbnail(contentID: $0, maxPixel: $1) },
                    preview: detail.preview, contentID: detail.contentID,
                    maxPixel: 1_600, onPixelSize: { imageSize = $0 }
                )
                .frame(height: 200)
                .padding(.horizontal, 12)
            }
            VSplitView {
                card {
                    ReadOnlyTextView(
                        text: model.detail.map(ClipboardModel.displayedText)
                            ?? model.emptyDetailText,
                        monospaced: true)
                }
                .frame(minHeight: 80)
                ReadOnlyTextView(
                    text: model.detail.map {
                        ClipboardModel.infoLines(
                            for: $0, imageSize: $0.preview == .image ? imageSize : nil
                        ).joined(separator: "\n")
                    }
                        ?? "",
                    monospaced: false
                )
                .frame(minHeight: 60, idealHeight: 150)
            }
        }
        .padding(.top, 8)
        .confirmationDialog("Sprache des Snippets", isPresented: $asksAboutSnippetLanguage) {
            Button("Shell") { model.saveAsSnippet(language: .shell) }
            Button("SQL") { model.saveAsSnippet(language: .sql) }
            Button("YAML") { model.saveAsSnippet(language: .yaml) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("ClipKnot erkennt die Sprache dieses Eintrags nicht. Bitte wählen.")
        }
        .confirmationDialog("Als „Kein Secret“ markieren?", isPresented: $asksAboutNotSecret) {
            Button("Markieren") { model.markNotSecret() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(
                "Der Text wird als normaler Zwischenablage-Eintrag gespeichert, auch im Suchindex, und künftig nicht mehr gesichert."
            )
        }
    }

    private var buttons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button("Kopieren", systemImage: "doc.on.doc") { model.copySelected() }
                    .disabled(!model.canCopy)
                Button(
                    model.detail?.isPinned == true ? "Lösen" : "Anheften",
                    systemImage: model.detail?.isPinned == true ? "pin.slash" : "pin"
                ) { model.togglePinned() }
                .disabled(model.detail == nil)
                Button(
                    model.detail?.isStarred == true ? "Markierung entfernen" : "Markieren",
                    systemImage: model.detail?.isStarred == true ? "star.slash" : "star"
                ) { model.toggleStarred() }
                .disabled(model.detail == nil)
                if model.pasteboardsEnabled { pasteboardMenu }
                Button(
                    "Als Snippet speichern", systemImage: "chevron.left.forwardslash.chevron.right"
                ) {
                    if model.saveAsSnippet() { asksAboutSnippetLanguage = true }
                }
                .disabled(!model.canCopy)
                Button("Löschen", systemImage: "trash") { model.deleteSelected() }
                    .disabled(model.detail == nil)
                if model.lastDeletedID != nil {
                    Button("Löschen rückgängig", systemImage: "arrow.uturn.backward") {
                        model.undoDelete()
                    }
                }
                Button("Exportieren …", systemImage: "square.and.arrow.up", action: onExport)
                    .disabled(!model.canExport)
                if model.hasParkedSecret {
                    Button("Aus Bitwarden abrufen", systemImage: "key") { model.fetchSecret() }
                        .disabled(model.isWorkingOnSecret)
                    Button("Kein Secret", systemImage: "lock.open") { asksAboutNotSecret = true }
                        .disabled(model.isWorkingOnSecret)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private var pasteboardMenu: some View {
        Menu("Pasteboard", systemImage: "rectangle.stack") {
            ForEach(model.pasteboardChoices, id: \.id) { board in
                Toggle(
                    board.name,
                    isOn: Binding(
                        get: { model.pasteboardMemberships.contains(board.id) },
                        set: { _ in model.togglePasteboard(board) }))
            }
            if !model.pasteboardChoices.isEmpty { Divider() }
            Button("Neues Pasteboard …", action: onNewPasteboard)
        }
        .fixedSize()
        .disabled(model.detail == nil)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 12)
    }
}
