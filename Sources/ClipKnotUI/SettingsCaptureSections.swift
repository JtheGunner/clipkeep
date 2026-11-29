import SwiftUI

/// What is captured and how long it is kept.
struct SettingsCaptureSections: View {
    @Bindable var model: SettingsModel
    @State private var confirmsBackfill = false

    var body: some View {
        Section("Erfassung") {
            Toggle(
                "Leerraum am Rand trimmen",
                isOn: Binding(
                    get: { model.trimsWhitespace }, set: { model.setTrimsWhitespace($0) }))
            Picker(
                "Mindestlänge",
                selection: Binding(
                    get: { model.minimumLength }, set: { model.setMinimumLength($0) })
            ) {
                ForEach(
                    SettingsModel.choices(
                        SettingsModel.minimumLengthPresets, including: model.minimumLength),
                    id: \.self
                ) { Text("\($0.formatted()) Zeichen").tag($0) }
            }
            Picker(
                "Maximallänge",
                selection: Binding(
                    get: { model.maximumLength }, set: { model.setMaximumLength($0) })
            ) {
                ForEach(
                    SettingsModel.choices(
                        SettingsModel.maximumLengthPresets, including: model.maximumLength),
                    id: \.self
                ) { Text("\($0.formatted()) Zeichen").tag($0) }
            }
            Picker(
                "Maximale Bildgrösse",
                selection: Binding(
                    get: { model.maximumImageBytes }, set: { model.setMaximumImageBytes($0) })
            ) {
                ForEach(
                    SettingsModel.choices(
                        SettingsModel.maximumImageMegabytePresets.map { $0 * 1_000_000 },
                        including: model.maximumImageBytes),
                    id: \.self
                ) { Text("\($0 / 1_000_000) MB").tag($0) }
            }
            Toggle(
                "Text in Bildern erkennen",
                isOn: Binding(
                    get: { model.recognisesImageText }, set: { model.setRecognisesImageText($0) }))
            Toggle(
                "Snippets automatisch erfassen",
                isOn: Binding(
                    get: { model.capturesSnippets }, set: { model.setCapturesSnippets($0) }))
            if model.services.promoter != nil { backfillRow }
        }
        Section("Aufbewahrung") {
            Picker(
                "Zwischenablage behalten",
                selection: Binding(
                    get: { model.retention }, set: { model.chooseRetention($0) })
            ) {
                ForEach(SettingsModel.retentionTitles, id: \.period) {
                    Text($0.title).tag($0.period)
                }
            }
        }
        .confirmationDialog(
            model.retentionPrompt.map {
                "Zwischenablage nach \(SettingsModel.title(of: $0.period)) bereinigen?"
            }
                ?? "",
            isPresented: Binding(
                get: { model.retentionPrompt != nil }, set: { if !$0 { model.cancelRetention() } }),
            presenting: model.retentionPrompt
        ) { _ in
            Button("Bereinigen", role: .destructive) { model.confirmRetention() }
            Button("Abbrechen", role: .cancel) { model.cancelRetention() }
        } message: { prompt in
            Text(
                "\(prompt.affected) Einträge, die älter sind und weder favorisiert noch angeheftet sind, werden beim nächsten Wartungslauf unwiderruflich gelöscht. Snippets bleiben erhalten. Diese Rückfrage kommt für diese Frist nur einmal."
            )
        }
    }

    @ViewBuilder private var backfillRow: some View {
        HStack {
            Button("Snippets aus der Zwischenablage übernehmen …") { confirmsBackfill = true }
                .disabled(!model.canBackfillSnippets)
            if model.backfill == .running {
                ProgressView().controlSize(.small)
                Text("Snippets werden übernommen …").foregroundStyle(.secondary)
            }
        }
        if case .finished(let text) = model.backfill {
            Text(text).font(AreaFont.note).foregroundStyle(.secondary)
        }
        Color.clear.frame(height: 0)
            .confirmationDialog(
                "Snippets aus der Zwischenablage übernehmen?", isPresented: $confirmsBackfill
            ) {
                Button("Übernehmen") { model.startBackfill() }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text(
                    "ClipKnot durchsucht die Zwischenablage nach Shell-, SQL- und YAML-Befehlen und übernimmt sie anonymisiert als Snippets. Gelöschte Snippets kommen nicht zurück, die Zwischenablage bleibt unverändert."
                )
            }
    }
}
