import SwiftUI

/// The search field of an `AreaToolbar`.
struct AreaToolbarSearch {
    let text: Binding<String>
    let prompt: String
}

/// The header bar every area builds from: actions first (add, rename, delete), then the filters
/// (pickers), then the search field. Each part sits in its own group, so the system draws the
/// buttons as Finder-style capsules, keeps a fixed gap between the groups and moves the groups
/// that no longer fit into the overflow menu when the window gets narrow.
///
/// Buttons in `actions` are plain `Button`s with a title and a symbol; the toolbar shows them as
/// icons, or with their titles when the user switches the toolbar to show labels.
struct AreaToolbar<Actions: View, Filters: View>: ToolbarContent {
    private let actions: Actions
    private let filters: Filters
    private let search: AreaToolbarSearch?

    init(
        search: AreaToolbarSearch? = nil,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder filters: () -> Filters
    ) {
        self.actions = actions()
        self.filters = filters()
        self.search = search
    }

    var body: some ToolbarContent {
        if Actions.self != EmptyView.self {
            ToolbarItemGroup { actions }
        }
        if Filters.self != EmptyView.self {
            Self.gap
            ToolbarItemGroup { filters }
        }
        if let search {
            Self.gap
            ToolbarItem {
                ToolbarSearchField(text: search.text, prompt: search.prompt)
            }
        }
    }

    /// The same gap between the groups in every area. The API exists in the macOS 26 SDK only;
    /// older toolchains (the release runner) and systems leave it out.
    @ToolbarContentBuilder private static var gap: some ToolbarContent {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.fixed)
            }
        #endif
    }
}

extension AreaToolbar where Filters == EmptyView {
    init(search: AreaToolbarSearch? = nil, @ViewBuilder actions: () -> Actions) {
        self.init(search: search, actions: actions, filters: { EmptyView() })
    }
}
