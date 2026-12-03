import SwiftUI

/// What is captured from the clipboard.
struct SettingsCaptureSection: View {
    @Bindable var model: SettingsModel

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
        }
    }
}

/// How long the clipboard history is kept.
struct SettingsRetentionSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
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
}
