import SwiftUI

/// How entries are pasted, including the paste queue.
struct SettingsPasteSection: View {
    @Bindable var model: SettingsModel

    var body: some View {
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
            WrappingLayout {
                Button("Warteschlange anzeigen …") { model.showQueue() }
                Button("Warteschlange leeren") { model.clearQueue() }
                    .disabled(model.queueCount == 0)
            }
        }
    }
}
