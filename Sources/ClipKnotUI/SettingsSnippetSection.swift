import SwiftUI

/// Whether copies are collected as snippets, the backfill from the clipboard history and the
/// cleaning of stored value remainders.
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
            if model.services.snippets != nil { remainderRow }
        }
    }

    @ViewBuilder private var remainderRow: some View {
        HStack {
            Button("Reste von Passwörtern bereinigen …") { model.startRemainderCheck() }
                .disabled(!model.canCleanRemainders)
            if model.remainderCleanup == .running {
                ProgressView().controlSize(.small)
                Text("Snippets werden geprüft …").foregroundStyle(.secondary)
            }
        }
        .confirmationDialog(
            "Reste von Passwörtern bereinigen?",
            isPresented: Binding(
                get: { model.remainderPrompt != nil },
                set: { if !$0 { model.cancelRemainderCleanup() } }),
            presenting: model.remainderPrompt
        ) { _ in
            Button("Bereinigen", role: .destructive) { model.confirmRemainderCleanup() }
            Button("Abbrechen", role: .cancel) { model.cancelRemainderCleanup() }
        } message: { affected in
            Text(
                "Betroffene Snippets: \(affected). Hinter einem Platzhalter wie <VALUE> steht dort noch ein Rest des ersetzten Werts. Er wird aus Texten, Kommentaren und Themen entfernt; Snippets werden nicht gelöscht. Das lässt sich nicht rückgängig machen."
            )
        }
        if case .finished(let text) = model.remainderCleanup {
            Text(text).font(AreaFont.note).foregroundStyle(.secondary)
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
