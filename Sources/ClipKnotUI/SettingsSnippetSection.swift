import SwiftUI

/// Whether copies are collected as snippets, and the backfill from the clipboard history.
struct SettingsSnippetCaptureSection: View {
    @Bindable var model: SettingsModel
    @State private var confirmsBackfill = false

    var body: some View {
        Section("Erfassung") {
            Toggle(
                "Snippets automatisch erfassen",
                isOn: Binding(
                    get: { model.capturesSnippets }, set: { model.setCapturesSnippets($0) }))
            if model.services.promoter != nil { backfillRow }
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
        if case .finished(let text) = model.backfill {
            Text(text).font(AreaFont.note).foregroundStyle(.secondary)
        }
    }
}
