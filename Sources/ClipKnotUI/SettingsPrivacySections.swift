import SwiftUI

/// What is ignored, which system permissions apply and how parked secrets are handled.
struct SettingsPrivacySections: View {
    @Bindable var model: SettingsModel
    @State private var newRule = ""
    @State private var exceptionText = ""

    var body: some View {
        Section("Ignorieren") {
            ForEach(model.ignoredApps) { app in
                HStack {
                    Text(app.name)
                    Spacer()
                    Button("Entfernen", systemImage: "minus.circle") {
                        model.stopIgnoringApp(app.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("„\(app.name)“ nicht mehr ignorieren")
                }
            }
            Menu("App ignorieren …") {
                let apps = model.ignorableApps()
                if apps.isEmpty { Text("Keine weiteren laufenden Apps") }
                ForEach(apps) { app in
                    Button(app.name) { model.ignoreApp(app.id) }
                }
            }
            ForEach(model.patterns, id: \.self) { pattern in
                HStack {
                    Text("/\(pattern)/").font(AreaFont.code)
                    Spacer()
                    Button("Entfernen", systemImage: "minus.circle") {
                        model.removeRule(pattern)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Regel entfernen")
                }
            }
            HStack {
                TextField(
                    "Inhaltsregel (regulärer Ausdruck)", text: $newRule, prompt: Text("^intern-")
                )
                .onSubmit(addRule)
                Button("Hinzufügen", action: addRule)
                    .disabled(newRule.isEmpty)
            }
            if let ruleMessage = model.ruleMessage {
                ToneLabel(tone: .failure, text: ruleMessage, font: AreaFont.note)
            }
            Text(
                "Kopien, auf die eine Regel passt, werden nicht gespeichert (geprüft werden die ersten 20 000 Zeichen)."
            )
            .font(AreaFont.note).foregroundStyle(.secondary)
        }
        Section("Systemberechtigungen") {
            if let hint = model.pasteboardHint {
                Button(hint) { model.openPasteboardSettings() }
                    .buttonStyle(.link)
            }
            LabeledContent("Fenstertitel (Bedienungshilfen)") {
                if model.accessibilityGranted {
                    Text("Erlaubt")
                } else {
                    Button("Erlauben …") { model.askForAccessibility() }
                }
            }
            LabeledContent("Browser-Adressen (Automation)") {
                if model.automationTitle == "Erlaubt" {
                    Text("Erlaubt")
                } else {
                    Button(model.automationTitle) { model.askForAutomation() }
                }
            }
            Toggle(
                "Safari-Kontext lesen (private Fenster nicht erkennbar)",
                isOn: Binding(get: { model.readsSafari }, set: { model.setReadsSafari($0) }))
        }
        Section("Secrets") {
            HStack {
                SecureField("Text, der kein Secret ist", text: $exceptionText)
                    .accessibilityLabel("Text, der kein Secret ist")
                Button("Als Ausnahme hinzufügen") {
                    if model.addException(text: exceptionText) { exceptionText = "" }
                }
                .disabled(exceptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text(
                "Kopien genau dieses Textes werden nicht mehr als Secret gesichert. Gespeichert wird nur ein Fingerabdruck, nie der Text."
            )
            .font(AreaFont.detail).foregroundStyle(.secondary)
            if model.exceptions.isEmpty {
                Text("Keine Ausnahmen").foregroundStyle(.secondary)
            }
            ForEach(model.exceptions, id: \.id) { exception in
                HStack {
                    VStack(alignment: .leading) {
                        Text(exception.label)
                        Text("Ausnahme entfernen: der Zwischenablage-Eintrag bleibt")
                            .font(AreaFont.detail).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Ausnahme entfernen", systemImage: "minus.circle") {
                        model.removeException(exception.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
        }
        if model.bitwarden.isAvailable {
            BitwardenSettingsSection(model: model.bitwarden)
        }
    }

    private func addRule() {
        guard !newRule.isEmpty else { return }
        if model.addRule(newRule) { newRule = "" }
    }
}
