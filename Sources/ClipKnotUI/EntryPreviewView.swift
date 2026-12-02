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

/// The first column of a clipboard row: the type icon, or the swatch or thumbnail of a colour or
/// image, and the title. Showing the last row asks the model for the next page.
struct ClipboardContentCell: View {
    let model: ClipboardModel
    let entry: EntryRow

    var body: some View {
        let row = entry.row
        AreaPrimaryLayout(hasLeading: true, title: row.title) {
            leading(of: row)
                .frame(width: EntryRowMetrics.iconSide, height: EntryRowMetrics.iconSide)
        }
        .onAppear {
            if entry.id == model.rows.last?.id { model.loadMoreEntries() }
        }
    }

    @ViewBuilder private func leading(of row: ClipboardRow) -> some View {
        if row.preview == .none {
            Image(systemName: row.symbolName)
                .foregroundStyle(AreaTone.color(for: row.contentKind))
                .help(row.typeName)
        } else {
            EntryPreviewView(
                thumbnail: { await model.thumbnail(contentID: $0, maxPixel: $1) },
                preview: row.preview, contentID: row.contentID,
                maxPixel: Int(EntryRowMetrics.iconSide) * 2,
                onPixelSize: { model.setPixelSize($0, for: row.contentID) }
            )
            .help(row.typeName)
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

/// The size column of a clipboard row.
struct ClipboardSizeCell: View {
    let model: ClipboardModel
    let row: ClipboardRow

    var body: some View {
        Text(
            ClipboardModel.sizeLabel(of: row, imageSize: model.imagePixelSizes[row.contentID])
                ?? ""
        )
        .foregroundStyle(.secondary)
        .lineLimit(1)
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

/// The status column of a list row: a pin, a star and a lock, in the colours of their tones.
struct ClipboardStatusCell: View {
    let row: ClipboardRow

    var body: some View {
        HStack(spacing: 4) {
            if row.isPinned {
                Image(systemName: AreaTone.pinned.symbolName)
                    .foregroundStyle(AreaTone.pinned.color)
                    .accessibilityLabel("angeheftet")
            }
            if row.isStarred {
                Image(systemName: "star.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("markiert")
            }
            if row.isSecret {
                Image(systemName: AreaTone.secret.symbolName)
                    .foregroundStyle(AreaTone.secret.color)
                    .accessibilityLabel("Secret")
            }
        }
    }
}
