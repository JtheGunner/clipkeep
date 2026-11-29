import SwiftUI

/// The search field of an `AreaToolbar`.
struct AreaToolbarSearch {
    let text: Binding<String>
    let prompt: String
}

/// The header bar every area builds from: actions first (add, rename, delete), then the help
/// button, then the filters (pickers), then the search field. The actions and the help button share
/// one group, with the help button always last, so the primary action is the first button. Each
/// group is drawn by the system as a Finder-style capsule and moves into the overflow menu when it
/// no longer fits in a narrow window.
///
/// Pass the help text as `help:`; never put a `HelpButton` into `actions`.
///
/// Buttons in `actions` are plain `Button`s with a title and a symbol; the toolbar shows them as
/// icons, or with their titles when the user switches the toolbar to show labels. Pickers in
/// `filters` take `.areaToolbarPicker()` so they share one width.
///
/// Gaps between the groups:
/// - macOS 26 built with a Swift 6.2 toolchain or newer: a fixed `ToolbarSpacer`.
/// - macOS 14 and 15, and builds with an older toolchain (such as the release runner): the same
///   gap as leading padding on the filter and search content, next to the system's own item
///   spacing. The result is close to, but not pixel-identical with, the macOS 26 look.
struct AreaToolbar<Actions: View, Filters: View>: ToolbarContent {
    /// Width shared by every picker in the filter group.
    static var pickerWidth: CGFloat { 140 }

    private static var groupGap: CGFloat { 8 }

    private let actions: Actions?
    private let filters: Filters?
    private let search: AreaToolbarSearch?
    private let help: String?

    init(
        search: AreaToolbarSearch? = nil,
        help: String? = nil,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder filters: () -> Filters
    ) {
        self.actions = actions()
        self.filters = filters()
        self.search = search
        self.help = help
    }

    var body: some ToolbarContent {
        if actions != nil || help != nil {
            ToolbarItemGroup {
                if let actions { actions }
                if let help { HelpButton(text: help) }
            }
        }
        if let filters {
            #if compiler(>=6.2)
                Self.gap
            #endif
            ToolbarItemGroup { filters.padding(.leading, Self.fallbackPadding) }
        }
        if let search {
            #if compiler(>=6.2)
                Self.gap
            #endif
            ToolbarItem {
                ToolbarSearchField(text: search.text, prompt: search.prompt)
                    .padding(.leading, Self.fallbackPadding)
            }
        }
    }

    /// Whether the system spacer API is available in this build and on this system.
    private static var usesSystemSpacer: Bool {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    private static var fallbackPadding: CGFloat { usesSystemSpacer ? 0 : groupGap }

    // Only declared for Swift 6.2 and newer: with an older toolchain the builder body would be
    // empty, which `ToolbarContentBuilder` rejects. The call sites use the same guard.
    #if compiler(>=6.2)
        @ToolbarContentBuilder private static var gap: some ToolbarContent {
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.fixed)
            }
        }
    #endif
}

extension AreaToolbar where Filters == EmptyView {
    /// A bar with actions (and optionally a search field), but no filters.
    init(
        search: AreaToolbarSearch? = nil, help: String? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.actions = actions()
        self.filters = nil
        self.search = search
        self.help = help
    }
}

extension AreaToolbar where Actions == EmptyView {
    /// A bar with filters (and optionally a search field), but no actions.
    /// `search` has no default and the label differs, so `AreaToolbar { ... }` stays unambiguous.
    init(
        search: AreaToolbarSearch?, help: String? = nil,
        @ViewBuilder filtersOnly filters: () -> Filters
    ) {
        self.actions = nil
        self.filters = filters()
        self.search = search
        self.help = help
    }
}

extension View {
    /// Gives a toolbar picker the width every area uses, the same horizontal inset as the search
    /// field, and truncates long titles with an ellipsis instead of running into the edge.
    func areaToolbarPicker() -> some View {
        lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, InputMetrics.horizontalInset)
            .frame(maxWidth: AreaToolbar<EmptyView, EmptyView>.pickerWidth)
    }
}
