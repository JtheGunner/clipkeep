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
            List(services.availableAreas, selection: $state.selectedArea) { area in
                Label {
                    Text(area.title)
                } icon: {
                    AreaIconTile(area: area)
                }
                .padding(.vertical, 3)
                .tag(area)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 280)
        } detail: {
            detail
                .navigationTitle(state.selectedArea.title)
                // Every area gets the same tall title bar: without any toolbar item the system
                // draws a short bar with a small title, and the sidebar no longer reaches the top.
                .toolbar { Self.placeholderToolbarItem }
        }
        .frame(minWidth: 760, minHeight: 480)
        // A module switched off while its area is open leaves the window on the default area.
        .onChange(of: services.enabledModules) {
            state.leaveUnavailableArea(in: services.availableAreas)
        }
    }

    @ToolbarContentBuilder private static var placeholderToolbarItem: some ToolbarContent {
        // The API exists in the macOS 26 SDK only; older toolchains (the release runner) skip it.
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                ToolbarItem(placement: .automatic) { Color.clear.frame(width: 1, height: 1) }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .automatic) { Color.clear.frame(width: 1, height: 1) }
            }
        #else
            ToolbarItem(placement: .automatic) { Color.clear.frame(width: 1, height: 1) }
        #endif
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
            SettingsAreaView(
                model: services.settings, importer: services.importer, transfer: services.transfer)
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
