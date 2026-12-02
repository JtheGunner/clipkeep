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
        EntryRowLayout(minHeight: EntryRowMetrics.singleLineRowHeight) {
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
                Text(row.title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                ClipboardEntityCell(entity: row.entity)
                    .frame(width: ClipboardRowColumns.entity, alignment: .leading)
                Text(ClipboardModel.sizeLabel(of: row, imageSize: imageSize) ?? "")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: ClipboardRowColumns.size, alignment: .leading)
                ClipboardStatusCell(row: row)
                    .frame(width: ClipboardRowColumns.status, alignment: .leading)
                AreaDateCell(date: row.copiedAt, style: .absolute)
                    .frame(width: ClipboardRowColumns.copied, alignment: .leading)
            }
            .font(AreaFont.detail)
        }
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

/// The widths of the columns after the title in a clipboard row, shared with the column header so
/// the titles sit exactly above their values.
enum ClipboardRowColumns {
    static let entity = AreaColumnWidth.name.bounds.max ?? AreaColumnWidth.name.bounds.ideal
    static let size = AreaColumnWidth.size.bounds.ideal
    static let status = AreaColumnWidth.status.bounds.ideal
    static let copied = AreaColumnWidth.absoluteDate.bounds.ideal
    /// The space a list puts between its edge and a row.
    static let listInset: CGFloat = 16
}

/// The column titles above the clipboard list; the rows have no header of their own.
struct ClipboardColumnHeader: View {
    var body: some View {
        HStack(spacing: EntryRowMetrics.spacing) {
            Text("Inhalt")
                .padding(.leading, EntryRowMetrics.iconSide + EntryRowMetrics.spacing)
            Spacer(minLength: 0)
            Text("Entität").frame(width: ClipboardRowColumns.entity, alignment: .leading)
            Text("Größe").frame(width: ClipboardRowColumns.size, alignment: .leading)
            Text("Status").frame(width: ClipboardRowColumns.status, alignment: .leading)
            Text("Kopiert").frame(width: ClipboardRowColumns.copied, alignment: .leading)
        }
        .font(AreaFont.detail.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, ClipboardRowColumns.listInset)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
    }
}
