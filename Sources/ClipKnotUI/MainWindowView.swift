import SwiftUI

/// The content of the main window: a sidebar of areas and the selected area next to it.
public struct MainWindowView: View {
    @Bindable private var state: MainWindowState

    public init(state: MainWindowState) {
        self.state = state
    }

    public var body: some View {
        NavigationSplitView {
            List(AppArea.allCases, selection: $state.selectedArea) { area in
                Label(area.title, systemImage: area.symbolName)
                    .tag(area)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 280)
        } detail: {
            AreaPlaceholderView(area: state.selectedArea)
                .navigationTitle(state.selectedArea.title)
        }
        .frame(minWidth: 760, minHeight: 480)
    }
}

#Preview {
    MainWindowView(state: MainWindowState(defaults: UserDefaults(suiteName: "preview")!))
}
