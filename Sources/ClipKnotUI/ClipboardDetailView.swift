import ClipKnotCore
import SwiftUI

/// The action buttons, the text of the shown entry and its details below.
struct ClipboardDetailView: View {
    @Bindable var model: ClipboardModel
    let handlers: ClipboardActionHandlers
    @State private var imageSize: PixelSize?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            buttons
            if let detail = model.detail, detail.preview != .none {
                EntryPreviewView(
                    thumbnail: { await model.thumbnail(contentID: $0, maxPixel: $1) },
                    preview: detail.preview, contentID: detail.contentID,
                    maxPixel: 1_600, onPixelSize: { imageSize = $0 }
                )
                .frame(height: 200)
                .padding(.horizontal, 12)
            }
            VSplitView {
                card {
                    ReadOnlyTextView(
                        text: model.detail.map(ClipboardModel.displayedText)
                            ?? model.emptyDetailText,
                        monospaced: true)
                }
                .frame(minHeight: 80)
                ReadOnlyTextView(
                    text: model.detail.map {
                        ClipboardModel.infoLines(
                            for: $0, imageSize: $0.preview == .image ? imageSize : nil
                        ).joined(separator: "\n")
                    }
                        ?? "",
                    monospaced: false
                )
                .frame(minHeight: 60, idealHeight: 150)
            }
        }
        .padding(.top, 8)
    }

    private var buttons: some View {
        WrappingLayout {
            ClipboardEntryActions(
                model: model, state: model.detailActionState, handlers: handlers)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .areaCard(.quaternary.opacity(0.5))
            .padding(.horizontal, 12)
    }
}
