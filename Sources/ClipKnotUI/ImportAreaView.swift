import ClipKnotCore
import SwiftUI
import UniformTypeIdentifiers

/// The import sections of the settings: choose a text file, check the preview and import; below
/// it, the imported files with a way to remove one.
struct ImportSections: View {
    @Bindable var model: ImportModel
    @State private var choosesFile = false
    @State private var removal: ImportedSource?

    var body: some View {
        Group {
            fileSection
            if model.phase != .idle { previewSection }
            importsSection
        }
        .fileImporter(
            isPresented: $choosesFile, allowedContentTypes: [.plainText, .text, .utf8PlainText]
        ) {
            if case .success(let url) = $0 { model.load(url) }
        }
        .confirmationDialog(
            removal.map {
                "\(ImportModel.entryCountText($0.entryCount)) aus „\($0.source)“ löschen?"
            } ?? "",
            isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
            presenting: removal
        ) { item in
            Button("Löschen", role: .destructive) { model.remove(item) }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text(
                "Löscht die Einträge, die nur aus diesem Import stammen. Einträge, die es schon vorher gab, bleiben. Gelöschte Einträge werden nach 30 Tagen endgültig entfernt."
            )
        }
        .task { model.reloadImports() }
        // The text of a file can hold years of private notes; leaving the area forgets it.
        .onDisappear { model.reset() }
    }

    // MARK: - File

    private var fileSection: some View {
        Section("Textdatei importieren") {
            HStack {
                HelpButton(text: HelpTexts.importFile)
                Text(
                    model.phase == .idle
                        ? "Eine Textdatei mit gesammelten Einträgen wählen." : model.fileName
                )
                .font(model.phase == .idle ? .body : AreaFont.heading)
                .foregroundStyle(model.phase == .idle ? .secondary : .primary)
                Spacer()
                Button(model.phase == .idle ? "Datei wählen …" : "Andere Datei …") {
                    choosesFile = true
                }
                .disabled([.reading, .confirming, .importing].contains(model.phase))
            }
        }
    }

    private var previewSection: some View {
        Section {
            Picker(
                "Einträge trennen an:",
                selection: Binding(get: { model.mode }, set: { model.setMode($0) })
            ) {
                ForEach(ImportModel.modes, id: \.mode) { Text($0.title).tag($0.mode) }
            }
            .disabled(model.phase != .ready)
            Text(model.summary)
                .font(AreaFont.note)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !model.sample.isEmpty {
                ReadOnlyTextView(text: model.sample, monospaced: true)
                    .frame(minHeight: 180)
                    .areaCard()
            }
            if model.phase == .importing || model.progress > 0 {
                ProgressView(value: model.progress)
            }
            if model.phase == .confirming {
                ProgressView().controlSize(.small)
            }
            if !model.retentionError.isEmpty {
                ToneLabel(tone: .failure, text: model.retentionError, font: AreaFont.note)
                    .textSelection(.enabled)
            }
            HStack {
                Spacer()
                if model.phase == .importing {
                    Button("Abbrechen") { model.cancelImport() }
                } else {
                    Button("Schliessen") { model.reset() }
                    Button("Importieren") { model.startImport() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!model.canImport || model.phase != .ready)
                }
            }
        }
        .importRetentionDialog(
            model.retentionPrompt, confirm: model.confirmExpiringImport,
            cancel: model.cancelExpiringImport)
    }

    // MARK: - Imports

    private var importsSection: some View {
        Section("Importe") {
            if model.imports.isEmpty {
                Text("Es gibt keine importierten Einträge.").foregroundStyle(.secondary)
            }
            ForEach(model.imports, id: \.source) { item in
                HStack {
                    VStack(alignment: .leading) {
                        Text(item.source)
                        Text(
                            "\(ImportModel.entryCountText(item.entryCount)), \(item.lastEntryAt.formatted(date: .abbreviated, time: .omitted))"
                        )
                        .font(AreaFont.detail)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Löschen …", systemImage: "trash") { removal = item }
                        .labelStyle(.iconOnly)
                        .help("Import löschen …")
                }
            }
            if !model.importsNote.isEmpty {
                HStack {
                    Text(model.importsNote).font(AreaFont.note)
                    Spacer()
                    if !model.lastRemoved.isEmpty {
                        Button("Rückgängig") { model.undoRemoval() }
                    }
                }
            }
        }
    }
}
