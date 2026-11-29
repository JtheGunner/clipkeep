import SwiftUI

/// The content of the main window: a sidebar of areas and the selected area next to it.
public struct MainWindowView: View {
    @Bindable private var state: MainWindowState
    private let services: AppServicesModel

    public init(state: MainWindowState, services: AppServicesModel) {
        self.state = state
        self.services = services
    }

    public var body: some View {
        NavigationSplitView {
            List(AppArea.allCases, selection: $state.selectedArea) { area in
                Label(area.title, systemImage: area.symbolName)
                    .tag(area)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 280)
        } detail: {
            detail
                .navigationTitle(state.selectedArea.title)
        }
        .frame(minWidth: 760, minHeight: 480)
    }

    @ViewBuilder private var detail: some View {
        switch services.status {
        case .starting:
            ProgressView("Datenbank wird geöffnet …")
        case .unavailable(let message):
            ContentUnavailableView(
                "Zwischenablage nicht verfügbar",
                systemImage: "exclamationmark.triangle",
                description: Text(message))
        case .ready:
            area
        }
    }

    @ViewBuilder private var area: some View {
        switch (state.selectedArea, services.services) {
        case (.templates, let services?):
            TemplatesAreaView(model: services.templates)
        case (.snippets, let services?):
            SnippetsAreaView(model: services.snippets)
        case (.settings, let services?):
            SettingsAreaView(model: services.settings)
        case (.importer, let services?):
            ImportAreaView(model: services.importer)
        case (.clipboard, let services?):
            ClipboardAreaView(model: services.clipboard)
        case (.notes, let services?):
            NotesAreaView(model: services.notes)
        case (.pasteboards, let services?):
            PasteboardsAreaView(model: services.pasteboards)
        default:
            AreaPlaceholderView(area: state.selectedArea)
        }
    }
}

#Preview("Bereit") {
    let services = AppServicesModel()
    return MainWindowView(
        state: MainWindowState(defaults: UserDefaults(suiteName: "preview")!), services: services)
}

#Preview("Nicht verfügbar") {
    let services = AppServicesModel()
    services.markUnavailable("Aufzeichnung inaktiv: Datenbank oder Einstellungen nicht lesbar")
    return MainWindowView(
        state: MainWindowState(defaults: UserDefaults(suiteName: "preview")!), services: services)
}
