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

/// What stands in front of an entry's title in a table: the type icon, or the swatch or thumbnail
/// of a colour or image. The clipboard and the pasteboards both use it.
struct EntryLeadingView: View {
    let contentID: Int64
    let kind: String
    let preview: EntryPreview
    let thumbnail: @MainActor (Int64, Int) async -> Thumbnail?
    var onPixelSize: (PixelSize?) -> Void = { _ in }

    var body: some View {
        Group {
            if preview == .none {
                Image(systemName: ClipboardRow.symbolName(for: kind))
                    .foregroundStyle(AreaTone.color(for: ContentKind(rawValue: kind) ?? .text))
            } else {
                EntryPreviewView(
                    thumbnail: thumbnail, preview: preview, contentID: contentID,
                    maxPixel: Int(EntryRowMetrics.iconSide) * 2, onPixelSize: onPixelSize)
            }
        }
        .frame(width: EntryRowMetrics.iconSide, height: EntryRowMetrics.iconSide)
        .help(ClipboardRow.typeName(for: kind))
    }
}

/// The first column of a clipboard row: the leading view, the title and the line under it.
/// Showing the last row asks the model for the next page.
struct ClipboardContentCell: View {
    let model: ClipboardModel
    let entry: EntryRow

    /// The row's content and tooltip, built from the list row only: a secret has its placeholder
    /// label there, never the secret itself.
    var layout: AreaPrimaryLayout<EntryLeadingView> {
        let row = entry.row
        return AreaPrimaryLayout(
            hasLeading: true, title: row.title,
            subtitle: ClipboardModel.detailLine(
                of: row, imageSize: model.imagePixelSizes[row.contentID]),
            // The size and marks are wider than the narrowest column.
            fullText: row.text, tooltipIncludesSubtitle: true
        ) {
            EntryLeadingView(
                contentID: row.contentID, kind: row.kindName, preview: row.preview,
                thumbnail: { await model.thumbnail(contentID: $0, maxPixel: $1) },
                onPixelSize: { model.setPixelSize($0, for: row.contentID) })
        }
    }

    var body: some View {
        layout.onAppear {
            if entry.id == model.rows.last?.id { model.loadMoreEntries() }
        }
    }
}

/// The day header line of the clipboard table, in the first column.
struct ClipboardDayCell: View {
    let day: Date

    var body: some View {
        Text(ClipboardFormat().dayTitle(day))
            .font(AreaFont.detail.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

/// The entity column of a list row: the repo, ticket or domain, and how many more there are.
struct ClipboardEntityCell: View {
    let entity: RowEntity?

    var body: some View {
        if let entity {
            Text(entity.value + (entity.othersCount > 0 ? " +\(entity.othersCount)" : ""))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help("\(entity.kindName): \(entity.value)")
        }
    }
}
