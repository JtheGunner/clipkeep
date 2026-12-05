import ClipKnotCore
import SwiftUI
import UniformTypeIdentifiers

/// The settings sections for taking the data out and bringing a backup back in.
struct DataTransferSections: View {
    @Bindable var model: DataTransferModel
    @State private var exportVariant = ExportVariant.backup
    @State private var choosesFolder = false
    @State private var choosesBackup = false

    var body: some View {
        Group {
            Section {
                ForEach(ExportVariant.allCases, id: \.self) { variant in
                    LabeledContent {
                        Button("Exportieren …") {
                            exportVariant = variant
                            choosesFolder = true
                        }
                        .disabled(model.isWorking)
                    } label: {
                        Text(variant.title)
                        Text(variant.detail)
                    }
                }
            } header: {
                Text("Export")
            } footer: {
                Text(
                    "Exportiert Zwischenablage, Snippets, Notizen, Pasteboards und Templates, auch wenn ein Modul ausgeschaltet ist. Secrets werden nie exportiert."
                )
            }
            .fileImporter(isPresented: $choosesFolder, allowedContentTypes: [.folder]) {
                if case .success(let url) = $0 { model.export(exportVariant, to: url) }
            }
            Section("Sicherung importieren") {
                LabeledContent {
                    Button("Sicherung wählen …") { choosesBackup = true }
                        .disabled(model.isWorking)
                } label: {
                    Text("Eine Datei, die mit «Sicherung» exportiert wurde.")
                    Text("Vorhandenes bleibt, nichts wird überschrieben oder doppelt angelegt.")
                }
                if model.isWorking {
                    ProgressView().controlSize(.small)
                }
                if !model.note.isEmpty {
                    ToneLabel(
                        tone: model.noteIsError ? .failure : .info, text: model.note,
                        font: AreaFont.note
                    )
                    .textSelection(.enabled)
                }
            }
            .fileImporter(isPresented: $choosesBackup, allowedContentTypes: [.data]) {
                if case .success(let url) = $0 { model.importBackup(url) }
            }
            .importRetentionDialog(
                model.retentionPrompt, confirm: model.confirmExpiringImport,
                cancel: model.cancelExpiringImport)
        }
    }
}
