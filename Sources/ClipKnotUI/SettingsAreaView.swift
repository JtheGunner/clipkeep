import AppKit
import ClipKnotCore
import SwiftUI

/// The settings area: a sidebar of panes and the form of the selected pane next to it.
struct SettingsAreaView: View {
    private static let sidebarWidth: CGFloat = 180

    @Bindable var model: SettingsModel
    @Bindable var importer: ImportModel
    @Bindable var transfer: DataTransferModel
    @Binding var pane: SettingsPane

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            form
        }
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

    private var sidebar: some View {
        List(SettingsPane.allCases, selection: $pane) { item in
            Label {
                Text(item.title)
            } icon: {
                AreaIconTile(area: item.area)
            }
            .padding(.vertical, 3)
            .tag(item)
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .frame(width: Self.sidebarWidth)
    }

    private var form: some View {
        Form {
            if let message = model.message {
                Section { ToneLabel(tone: .failure, text: message, font: AreaFont.note) }
            }
            if let module = pane.module {
                SettingsModuleSection(model: model, module: module)
            }
            ForEach(pane.sections, id: \.self) { section in
                view(for: section)
                    .disabled(!pane.areOptionsEnabled(modules: model.enabledModules))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        // Every pane is a form of its own and starts at its top.
        .id(pane)
    }

    @ViewBuilder private func view(for section: SettingsSection) -> some View {
        switch section {
        case .start: SettingsStartSection(model: model)
        case .notifications: SettingsNotificationsSection(model: model)
        case .tools: SettingsToolsSection(model: model)
        case .appearance: SettingsAppearanceSection(model: model)
        case .permissions: SettingsPermissionsSection(model: model)
        case .scriptInterface: SettingsScriptInterfaceSection(model: model)
        case .textImport: ImportSections(model: importer)
        case .dataTransfer: DataTransferSections(model: transfer)
        case .paste: SettingsPasteSection(model: model)
        case .capture: SettingsCaptureSection(model: model)
        case .retention: SettingsRetentionSection(model: model)
        case .ignoring: SettingsIgnoringSection(model: model)
        case .secrets: SettingsSecretsSection(model: model)
        case .bitwarden:
            if model.bitwarden.isAvailable {
                BitwardenSettingsSection(model: model.bitwarden)
            }
        case .snippetCapture: SettingsSnippetCaptureSection(model: model)
        case .noteColors: NoteColorsSettingsSection()
        }
    }
}
