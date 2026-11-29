import SwiftUI

/// A topic selection that opens as a popover right below its button, with a bounded height,
/// scrolling and, for many topics, a search field. Reusable for any topic filter.
struct TopicPicker: View {
    let options: [TopicOption]
    @Binding var selection: String?
    var allLabel = "Alle Themen"

    @State private var isOpen = false
    @State private var model = TopicPickerModel(options: [])
    @FocusState private var searchFocused: Bool

    private static let maxListHeight: CGFloat = 280

    var body: some View {
        Button {
            model = TopicPickerModel(options: options)
            model.reset(selection: selection)
            isOpen.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(selection ?? allLabel).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { content }
    }

    private var content: some View {
        VStack(spacing: 8) {
            if model.offersSearch {
                TextField("Themen durchsuchen", text: $model.searchText)
                    .textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .onChange(of: model.searchText) { model.searchTextChanged() }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        row(title: allLabel, topic: nil, index: 0)
                        ForEach(Array(model.visibleOptions.enumerated()), id: \.element.name) {
                            row(title: "\($1.name) (\($1.count))", topic: $1.name, index: $0 + 1)
                        }
                        if model.visibleOptions.isEmpty {
                            Text("Kein Thema gefunden").foregroundStyle(.secondary).padding(6)
                        }
                    }
                }
                .frame(maxHeight: Self.maxListHeight)
                .fixedSize(horizontal: false, vertical: true)
                .onChange(of: model.highlightedRow) { proxy.scrollTo(model.highlightedRow) }
            }
        }
        .padding(10)
        .frame(width: 260)
        .focusable(!model.offersSearch)
        .focusEffectDisabled()
        .onKeyPress(.downArrow) { handle { model.moveHighlight(by: 1) } }
        .onKeyPress(.upArrow) { handle { model.moveHighlight(by: -1) } }
        .onKeyPress(.return) { handle { choose(model.highlightedTopic) } }
        .onAppear { searchFocused = model.offersSearch }
    }

    private func row(title: String, topic: String?, index: Int) -> some View {
        Button {
            choose(topic)
        } label: {
            HStack {
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
                if topic == selection { Image(systemName: "checkmark") }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .background(
                index == model.highlightedRow ? Color.accentColor.opacity(0.2) : .clear,
                in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .id(index)
    }

    private func handle(_ action: () -> Void) -> KeyPress.Result {
        action()
        return .handled
    }

    private func choose(_ topic: String?) {
        selection = topic
        isOpen = false
    }
}
