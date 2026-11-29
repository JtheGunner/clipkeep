import ClipKnotCore
import SwiftUI

/// The colour swatch or image thumbnail of an entry: a small square in a list row, or a large
/// area above the text in the detail. An image shows a grey placeholder until its thumbnail is
/// made; the model makes it off the main thread, so scrolling a list of images never stalls.
struct EntryPreviewView: View {
    let model: ClipboardModel
    let preview: EntryPreview
    let contentID: Int64
    /// The longer side of the thumbnail to make, in pixels.
    let maxPixel: Int
    /// Called with the pixel size of an image once its thumbnail is ready.
    var onPixelSize: (PixelSize?) -> Void = { _ in }
    @State private var thumbnail: Thumbnail?

    var body: some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
            .task(id: contentID) {
                thumbnail = nil
                onPixelSize(nil)
                guard preview == .image else { return }
                let made = await model.thumbnail(contentID: contentID, maxPixel: maxPixel)
                thumbnail = made
                onPixelSize(made?.originalSize)
            }
    }

    @ViewBuilder private var content: some View {
        switch preview {
        case .none:
            Color.clear
        case .color(let swatch):
            Color(
                .sRGB, red: swatch.red, green: swatch.green, blue: swatch.blue,
                opacity: swatch.alpha
            )
            .accessibilityLabel("Farbe \(swatch.hex)")
        case .image:
            ZStack {
                Rectangle().fill(.quaternary)
                if let thumbnail {
                    Image(decorative: thumbnail.image, scale: 1)
                        .resizable()
                        .scaledToFit()
                }
            }
            .accessibilityLabel("Bildvorschau")
        }
    }
}

/// One row of the entry list: the type icon, or the swatch or thumbnail of a colour or image.
struct ClipboardEntryRowView: View {
    static let previewSide: CGFloat = 32

    let model: ClipboardModel
    let row: ClipboardRow
    @State private var imageSize: PixelSize?

    var body: some View {
        HStack(spacing: 8) {
            if row.preview == .none {
                Image(systemName: row.symbolName)
                    .foregroundStyle(.tint)
                    .frame(width: 20)
                    .help(row.typeName)
            } else {
                EntryPreviewView(
                    model: model, preview: row.preview, contentID: row.contentID,
                    maxPixel: Int(Self.previewSide) * 2, onPixelSize: { imageSize = $0 }
                )
                .frame(width: Self.previewSide, height: Self.previewSide)
                .help(row.typeName)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).lineLimit(1).truncationMode(.tail)
                Text(ClipboardModel.subtitle(of: row, imageSize: imageSize))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }
}
