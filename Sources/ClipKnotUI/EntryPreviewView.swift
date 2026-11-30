import ClipKnotCore
import SwiftUI

/// The colour swatch or image thumbnail of an entry: a small square in a list row, or a large
/// area above the text in the detail. An image shows a grey placeholder until its thumbnail is
/// made; the model makes it off the main thread, so scrolling a list of images never stalls.
struct EntryPreviewView: View {
    /// Makes the thumbnail of a stored image: its content id and the longer side in pixels.
    let thumbnail: @MainActor (Int64, Int) async -> Thumbnail?
    let preview: EntryPreview
    let contentID: Int64
    /// The longer side of the thumbnail to make, in pixels.
    let maxPixel: Int
    /// Called with the pixel size of an image once its thumbnail is ready.
    var onPixelSize: (PixelSize?) -> Void = { _ in }
    @State private var made: Thumbnail?

    var body: some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(AreaColor.separator.color))
            .task(id: contentID) {
                made = nil
                onPixelSize(nil)
                guard preview == .image else { return }
                let result = await thumbnail(contentID, maxPixel)
                made = result
                onPixelSize(result?.originalSize)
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
                Rectangle().fill(AreaColor.placeholder.color)
                if let made {
                    Image(decorative: made.image, scale: 1)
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
    static let previewSide: CGFloat = EntryRowMetrics.iconSide

    let model: ClipboardModel
    let row: ClipboardRow
    @State private var imageSize: PixelSize?

    var body: some View {
        EntryRowLayout {
            if row.preview == .none {
                Image(systemName: row.symbolName)
                    .foregroundStyle(AreaTone.color(for: row.contentKind))
                    .help(row.typeName)
            } else {
                EntryPreviewView(
                    thumbnail: { await model.thumbnail(contentID: $0, maxPixel: $1) },
                    preview: row.preview, contentID: row.contentID,
                    maxPixel: Int(Self.previewSide) * 2, onPixelSize: { imageSize = $0 }
                )
                .help(row.typeName)
            }
        } content: {
            HStack(spacing: EntryRowMetrics.spacing) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title).lineLimit(1).truncationMode(.tail)
                    HStack(spacing: 4) {
                        if row.isPinned {
                            Image(systemName: AreaTone.pinned.symbolName)
                                .foregroundStyle(AreaTone.pinned.color)
                                .accessibilityLabel("angeheftet")
                        }
                        if row.isSecret {
                            ToneLabel(tone: .secret, text: "Secret")
                        }
                        Text(ClipboardModel.subtitle(of: row, imageSize: imageSize))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .font(AreaFont.detail)
                }
                Spacer(minLength: 0)
                AreaDateCell(date: row.copiedAt, style: .absolute)
                    .frame(width: AreaColumnWidth.absoluteDate.bounds.ideal, alignment: .leading)
            }
        }
    }
}
