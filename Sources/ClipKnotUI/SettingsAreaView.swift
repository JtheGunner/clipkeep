import AppKit
import ClipKnotCore
import SwiftUI

/// The settings area: general behaviour, pasting, capture, retention, privacy and the look.
struct SettingsAreaView: View {
    @Bindable var model: SettingsModel
    @Bindable var importer: ImportModel
    @Bindable var transfer: DataTransferModel

    var body: some View {
        Form {
            if let message = model.message {
                Section { ToneLabel(tone: .failure, text: message, font: AreaFont.note) }
            }
            generalSection
            pasteSection
            SettingsCaptureSections(model: model)
            SettingsPrivacySections(model: model)
            modulesSection
            NoteColorsSettingsSection()
            scriptInterfaceSection
            ImportSections(model: importer)
            DataTransferSections(model: transfer)
            appearanceSection
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .task {
            model.refreshPermissions()
            model.bitwarden.refresh()
            // The controls also change elsewhere (the palette, the queue), so the area follows.
            while !Task.isCancelled {
                model.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) {
            _ in
            model.refreshPermissions()
            model.bitwarden.refresh()
        }
    }

    private var generalSection: some View {
        Section("Allgemein") {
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
            Button("Suchpalette öffnen") { model.showPalette() }
                .help("Für den Fall, dass eine andere App den Kurzbefehl der Palette belegt.")
            Button("Kurzbefehle …") { model.showShortcuts() }
            Button("Filter verwalten …") { model.showFilterEditor() }
        }
    }

    private var modulesSection: some View {
        Section {
            ForEach(AppModule.allCases, id: \.self) { module in
                Toggle(
                    isOn: Binding(
                        get: { model.enabledModules.contains(module) },
                        set: { model.setModule(module, enabled: $0) })
                ) {
                    Text(module.title)
                    Text(module.detail)
                }
            }
        } header: {
            Text("Module")
        } footer: {
            Text(
                "Ein ausgeschaltetes Modul verschwindet aus dem Fenster, den Menüs, der Palette und den Kurzbefehlen. Seine Daten bleiben erhalten."
            )
        }
    }

    private var scriptInterfaceSection: some View {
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

    private var pasteSection: some View {
        Section("Einfügen") {
            Toggle(
                "Zwischenablage nach dem Einfügen wiederherstellen",
                isOn: Binding(
                    get: { model.restoresClipboard }, set: { model.setRestoresClipboard($0) }))
            Toggle(
                "Nächste Einfügung vorschlagen",
                isOn: Binding(
                    get: { model.suggestsNextPaste }, set: { model.setSuggestsNextPaste($0) }))
            Toggle(
                "Sequenz-Modus (neue Kopien an die Warteschlange anhängen)",
                isOn: Binding(
                    get: { model.isSequenceMode }, set: { model.setSequenceMode($0) }))
            LabeledContent(
                "Warteschlange",
                value: model.queueCount == 0 ? "leer" : ImportModel.entryCountText(model.queueCount)
            )
            HStack {
                Button("Warteschlange anzeigen …") { model.showQueue() }
                Button("Warteschlange leeren") { model.clearQueue() }
                    .disabled(model.queueCount == 0)
            }
        }
    }

    private var appearanceSection: some View {
        Section("Darstellung") {
            Picker(
                "Erscheinungsbild",
                selection: appearanceBinding(\.mode)
            ) {
                ForEach(AppearanceMode.allCases, id: \.self) { Text($0.title) }
            }
            Picker("Akzentfarbe (Typ-Symbole)", selection: appearanceBinding(\.accent)) {
                ForEach(AccentColor.allCases, id: \.self) { Text($0.title) }
            }
            .help("Die Akzentfarbe färbt die Typ-Symbole in der Palette.")
            Picker("Schriftgrösse", selection: appearanceBinding(\.textSize)) {
                ForEach(TextSize.allCases, id: \.self) { Text($0.title) }
            }
            Picker("Zeilendichte", selection: appearanceBinding(\.density)) {
                ForEach(RowDensity.allCases, id: \.self) { Text($0.title) }
            }
            Button("Zurücksetzen") { model.resetAppearance() }
                .disabled(model.appearance == .standard)
        }
    }

    private func appearanceBinding<Value>(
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
