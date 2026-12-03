import ClipKnotCore
import SwiftUI

/// The switch at the top of a module's pane.
struct SettingsModuleSection: View {
    @Bindable var model: SettingsModel
    let module: AppModule

    var body: some View {
        Section {
            Toggle(
                isOn: Binding(
                    get: { model.enabledModules.contains(module) },
                    set: { model.setModule(module, enabled: $0) })
            ) {
                Text(module.title)
                Text(module.detail)
            }
        } header: {
            Text("Modul")
        } footer: {
            Text(
                "Ein ausgeschaltetes Modul verschwindet aus dem Fenster, den Menüs, der Palette und den Kurzbefehlen. Seine Daten bleiben erhalten."
            )
        }
    }
}
