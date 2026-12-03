import SwiftUI

/// The Bitwarden vault: status, unlocking and moving the parked secrets over.
struct BitwardenSettingsSection: View {
    @Bindable var model: BitwardenSettingsModel
    @State private var asksForPassword = false
    @State private var masterPassword = ""
    @State private var confirmsInstall = false

    var body: some View {
        Section("Bitwarden") {
            ToneLabel(tone: model.isUnlocked ? .success : .warning, text: model.statusText)
                .font(AreaFont.note)
            if let progress = model.progressText {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(progress).foregroundStyle(.secondary)
                }
            }
            if let message = model.message {
                Text(message).font(AreaFont.note).foregroundStyle(.secondary)
            }
            WrappingLayout {
                if model.canInstall {
                    Button("Bitwarden-CLI installieren …") { confirmsInstall = true }
                }
                Button("Entsperren und Secrets übertragen …") { asksForPassword = true }
                    .disabled(!model.unlockEnabled)
                Button("Geparkte Secrets jetzt übertragen") { model.transfer() }
                    .disabled(!model.transferEnabled)
                Button("Sperren") { model.lock() }
                    .disabled(!model.lockEnabled)
            }
        }
        .sheet(isPresented: $asksForPassword, onDismiss: { masterPassword = "" }) {
            passwordSheet
        }
        .confirmationDialog(
            "Bitwarden-CLI installieren", isPresented: $confirmsInstall
        ) {
            Button("Installieren") { model.install() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("ClipKnot führt „brew install bitwarden-cli“ aus. Das kann einige Minuten dauern.")
        }
    }

    private var passwordSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bitwarden entsperren").font(AreaFont.heading)
            Text("Das Masterpasswort wird nur an Bitwarden übergeben und nicht gespeichert.")
                .font(AreaFont.note).foregroundStyle(.secondary)
            InputField(text: $masterPassword, prompt: "Masterpasswort", isSecure: true)
                .onSubmit(unlock)
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { asksForPassword = false }
                Button("Entsperren", action: unlock)
                    .keyboardShortcut(.defaultAction)
                    .disabled(masterPassword.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func unlock() {
        guard !masterPassword.isEmpty else { return }
        let password = masterPassword
        masterPassword = ""
        asksForPassword = false
        model.unlock(masterPassword: password)
    }
}
