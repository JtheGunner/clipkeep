import ClipKnotCore
import SwiftUI

// The sections of the general pane, apart from the import and the export.

/// Whether ClipKnot records and whether it starts at login.
struct SettingsStartSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section("Start") {
            Toggle(
                "Aufzeichnung pausieren",
                isOn: Binding(get: { model.isPaused }, set: { model.setPaused($0) }))
            if model.services.launchAtLogin != nil {
                Toggle(
                    "Beim Anmelden starten",
                    isOn: Binding(
                        get: { model.launchesAtLogin }, set: { _ in model.toggleLaunchAtLogin() }))
                if let launchMessage = model.launchMessage {
                    Text(launchMessage).font(AreaFont.note).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The confirmation of copy actions, and whether the system lets notifications through.
struct SettingsNotificationsSection: View {
    let model: SettingsModel

    var body: some View {
        Section("Mitteilungen") {
            Toggle(
                "Beim Kopieren benachrichtigen",
                isOn: Binding(
                    get: { model.notifiesOnCopy }, set: { model.setNotifiesOnCopy($0) }))
            if let permission = model.notificationPermission {
                LabeledContent("Mitteilungsberechtigung") {
                    if permission == .allowed {
                        Text(SettingsModel.notificationTitle(permission))
                    } else {
                        Button(SettingsModel.notificationTitle(permission)) {
                            model.askForNotifications()
                        }
                    }
                }
            }
        }
    }
}

/// The windows reached from the settings:the palette, the shortcuts and the filter editor.
struct SettingsToolsSection: View {
    let model: SettingsModel

    var body: some View {
        Section("Palette, Kurzbefehle und Filter") {
            Button("Suchpalette öffnen") { model.showPalette() }
                .help("Für den Fall, dass eine andere App den Kurzbefehl der Palette belegt.")
            Button("Kurzbefehle …") { model.showShortcuts() }
            Button("Filter verwalten …") { model.showFilterEditor() }
        }
    }
}

/// The look of the palette and the floating windows.
struct SettingsAppearanceSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section("Darstellung") {
            Picker("Erscheinungsbild", selection: binding(\.mode)) {
                ForEach(AppearanceMode.allCases, id: \.self) { Text($0.title) }
            }
            Picker("Akzentfarbe (Typ-Symbole)", selection: binding(\.accent)) {
                ForEach(AccentColor.allCases, id: \.self) { Text($0.title) }
            }
            .help("Die Akzentfarbe färbt die Typ-Symbole in der Palette.")
            Picker("Schriftgrösse", selection: binding(\.textSize)) {
                ForEach(TextSize.allCases, id: \.self) { Text($0.title) }
            }
            Picker("Zeilendichte", selection: binding(\.density)) {
                ForEach(RowDensity.allCases, id: \.self) { Text($0.title) }
            }
            Button("Zurücksetzen") { model.resetAppearance() }
                .disabled(model.appearance == .standard)
        }
    }

    private func binding<Value>(
        _ keyPath: WritableKeyPath<AppearanceSettings, Value>
    ) -> Binding<Value> {
        Binding(
            get: { model.appearance[keyPath: keyPath] },
            set: {
                var changed = model.appearance
                changed[keyPath: keyPath] = $0
                model.setAppearance(changed)
            })
    }
}

/// Which system permissions apply.
struct SettingsPermissionsSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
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
    }
}

/// The switch of the scriptable interface.
struct SettingsScriptInterfaceSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Section {
            Toggle(
                "Skript-Schnittstelle aktivieren",
                isOn: Binding(
                    get: { model.isScriptInterfaceOn }, set: { model.setScriptInterface($0) })
            )
            .help(HelpTexts.scriptInterface)
            if let problem = model.scriptInterfaceProblem {
                ToneLabel(tone: .failure, text: problem, font: AreaFont.note)
            }
        } header: {
            Text("Skript-Schnittstelle")
        } footer: {
            Text(
                "Die Schnittstelle ist standardmäßig ausgeschaltet. Solange sie an ist, kann jedes Programm, das unter deinem macOS-Benutzer läuft, deinen Verlauf ohne Secrets über den Befehl „clipknot“ lesen. Secrets werden nie herausgegeben. ClipKnot muss dafür laufen."
            )
        }
    }
}
