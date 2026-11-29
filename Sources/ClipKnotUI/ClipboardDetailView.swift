import ClipKnotCore
import SwiftUI

/// The action buttons, the text of the shown entry and its details below.
struct ClipboardDetailView: View {
    @Bindable var model: ClipboardModel
    let handlers: ClipboardActionHandlers
    @State private var imageSize: PixelSize?

    var body: some View {
        VStack(alignment: .leading, spacing: AreaSpacing.section) {
            buttons
            if let detail = model.detail, detail.preview != .none {
                EntryPreviewView(
                    thumbnail: { await model.thumbnail(contentID: $0, maxPixel: $1) },
                    preview: detail.preview, contentID: detail.contentID,
                    maxPixel: 1_600, onPixelSize: { imageSize = $0 }
                )
                .frame(height: 200)
                .padding(.horizontal, AreaSpacing.inset)
            }
            VSplitView {
                card {
                    ReadOnlyTextView(
                        text: model.detail.map(ClipboardModel.displayedText)
                            ?? model.emptyDetailText,
                        monospaced: true)
                }
                .frame(minHeight: 80)
                Group {
                    if let info = model.info(
                        imageSize: model.detail?.preview == .image ? imageSize : nil)
                    {
                        EntryInfoView(info: info)
                            .padding(.top, AreaSpacing.section)
                    } else {
                        Color.clear
                    }
                }
                .frame(minHeight: 80, idealHeight: 180)
            }
        }
        .padding(.top, AreaSpacing.paneTop)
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
            .areaCard(.quaternary.opacity(0.5))
            .padding(.horizontal, AreaSpacing.inset)
    }
}
