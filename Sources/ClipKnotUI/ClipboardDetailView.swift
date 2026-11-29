import ClipKnotCore
import SwiftUI

/// The action buttons above the shown entry: its preview and text on the left, its details on the
/// right, with a divider between them the user can drag.
struct ClipboardDetailView: View {
    @Bindable var model: ClipboardModel
    let handlers: ClipboardActionHandlers
    @State private var imageSize: PixelSize?

    var body: some View {
        VStack(alignment: .leading, spacing: AreaSpacing.section) {
            buttons
            if let info = model.info(imageSize: model.detail?.preview == .image ? imageSize : nil) {
                ResizableSplit(area: "clipboard", layout: .detailParts) {
                    content
                } second: {
                    EntryInfoView(info: info)
                }
            } else {
                content
            }
        }
        .padding(.top, AreaSpacing.paneTop)
    }

    /// The preview of a colour or an image, when the entry has one, and the text of the entry. The
    /// card keeps the same gap to the bottom of the pane as to its sides.
    private var content: some View {
        VStack(alignment: .leading, spacing: AreaSpacing.section) {
            if let detail = model.detail, detail.preview != .none {
                EntryPreviewView(
                    thumbnail: { await model.thumbnail(contentID: $0, maxPixel: $1) },
                    preview: detail.preview, contentID: detail.contentID,
                    maxPixel: 1_600, onPixelSize: { imageSize = $0 }
                )
                .frame(minHeight: 60, maxHeight: 200)
                .padding(.horizontal, AreaSpacing.inset)
            }
            card {
                ReadOnlyTextView(
                    text: model.detail.map(ClipboardModel.displayedText)
                        ?? model.emptyDetailText,
                    monospaced: true)
            }
            .frame(minHeight: 60)
        }
        .padding(.bottom, AreaSpacing.inset)
    }

    private var buttons: some View {
        WrappingLayout {
            ClipboardEntryActions(
                model: model, state: model.detailActionState, handlers: handlers)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AreaSpacing.inset)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .areaCard()
            .padding(.horizontal, AreaSpacing.inset)
    }
}
