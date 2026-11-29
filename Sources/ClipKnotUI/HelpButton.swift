import SwiftUI

/// A question-mark icon that explains an area: hovering over it, or clicking it, shows the help
/// text in a popover. The texts live in `HelpTexts`.
struct HelpButton: View {
    let text: String
    @State private var isShown = false
    @State private var isHovering = false

    var body: some View {
        Button("Hilfe", systemImage: "questionmark.circle") { isShown.toggle() }
            .labelStyle(.iconOnly)
            .help("Hilfe anzeigen")
            .onHover { inside in
                isHovering = inside
                if inside { isShown = true }
            }
            .popover(isPresented: $isShown, arrowEdge: .bottom) {
                Text(text)
                    .font(AreaFont.detail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 320, alignment: .leading)
                    .padding(12)
            }
    }
}
