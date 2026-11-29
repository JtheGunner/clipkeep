import SwiftUI

/// What stands in front of the title of a row of an `AreaList`.
enum AreaListLeading: Equatable {
    case none
    /// A symbol of the system symbol set.
    case symbol(String)
    /// A small coloured dot, like the paper colour of a note.
    case dot(Color)
}

/// The text a row of an `AreaList` shows. The subtitle is left out when there is none.
struct AreaListRowContent {
    var leading: AreaListLeading = .none
    let title: String
    var subtitle: String?
}

/// An empty state in the style of every area: a symbol, a title and one line of help.
struct AreaEmptyState: View, Equatable {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(description))
    }

    /// The notes area; also tells when the notes could not be read.
    static func notes(loadFailed: Bool) -> AreaEmptyState {
        AreaEmptyState(
            title: loadFailed ? "Notizen nicht lesbar" : "Keine Notizen", systemImage: "note.text",
            description: loadFailed
                ? "Die Notizen konnten nicht geladen werden."
                : "Lege oben eine Notiz an oder drücke ⌃⌥K.")
    }

    static let pasteboards = AreaEmptyState(
        title: "Keine Pasteboards", systemImage: "rectangle.stack",
        description: "Lege oben ein Pasteboard an.")

    static let templates = AreaEmptyState(
        title: "Keine Templates", systemImage: "doc.text",
        description: "Lege rechts das erste Template an.")
}

/// The list column shared by the areas with a list on the left and a detail on the right: one
/// row layout, one spacing and one selection, so the notes, pasteboards and templates look alike.
/// While there are no items the list shows its empty state.
struct AreaList<Item, ID: Hashable, Accessory: View>: View {
    let items: [Item]
    let id: KeyPath<Item, ID>
    @Binding var selection: ID?
    let empty: AreaEmptyState
    let content: (Item) -> AreaListRowContent
    let accessory: (Item) -> Accessory

    static var rowSpacing: CGFloat { 8 }
    static var dotSize: CGFloat { 12 }
    static var symbolWidth: CGFloat { 20 }
    static var rowPadding: CGFloat { 2 }
    /// Every row is as high as one with a title and a subtitle, so rows without a subtitle match.
    static var minimumRowHeight: CGFloat { 34 }

    init(
        items: [Item], id: KeyPath<Item, ID>, selection: Binding<ID?>, empty: AreaEmptyState,
        content: @escaping (Item) -> AreaListRowContent,
        @ViewBuilder accessory: @escaping (Item) -> Accessory
    ) {
        self.items = items
        self.id = id
        self._selection = selection
        self.empty = empty
        self.content = content
        self.accessory = accessory
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(items, id: id) { item in
                row(for: item)
                    .tag(item[keyPath: id])
            }
        }
        .overlay {
            if items.isEmpty { empty }
        }
    }

    private func row(for item: Item) -> some View {
        let row = content(item)
        return HStack(spacing: Self.rowSpacing) {
            leading(row.leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).lineLimit(1)
                if let subtitle = row.subtitle {
                    Text(subtitle)
                        .font(AreaFont.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            accessory(item)
        }
        .padding(.vertical, Self.rowPadding)
        .frame(minHeight: Self.minimumRowHeight, alignment: .leading)
    }

    @ViewBuilder private func leading(_ leading: AreaListLeading) -> some View {
        switch leading {
        case .none:
            EmptyView()
        case .symbol(let name):
            Image(systemName: name)
                .foregroundStyle(.secondary)
                .frame(width: Self.symbolWidth)
        case .dot(let color):
            Circle()
                .fill(color)
                .overlay(Circle().stroke(.secondary.opacity(0.4)))
                .frame(width: Self.dotSize, height: Self.dotSize)
        }
    }
}

extension AreaList where Accessory == EmptyView {
    init(
        items: [Item], id: KeyPath<Item, ID>, selection: Binding<ID?>, empty: AreaEmptyState,
        content: @escaping (Item) -> AreaListRowContent
    ) {
        self.init(items: items, id: id, selection: selection, empty: empty, content: content) { _ in
            EmptyView()
        }
    }
}
