import AppKit
import ClipKnotCore

/// The colour swatch or image thumbnail of an entry, drawn in a list row or large in the detail.
/// An image shows a grey placeholder until its thumbnail is made off the main thread, so a list
/// never waits for a decode; thumbnails come from the shared cache.
@MainActor
final class PreviewIconView: NSView {
    private let maxPixel: Int
    private var shownContentID: Int64?

    /// `maxPixel` is the longer side of the thumbnail to make: twice the view's points for a list
    /// row (sharp on a Retina screen), more for the detail.
    init(maxPixel: Int) {
        self.maxPixel = maxPixel
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Metrics.Radius.card / 2
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.contentsGravity = .resizeAspect
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.borderColor = NSColor.separatorColor.cgColor
        if case .color(let swatch)? = shownColor { apply(swatch) }
    }

    private var shownColor: EntryPreview?

    /// Shows `preview`. `onPixelSize` is called with the pixel size of an image once it is known.
    func show(
        _ preview: EntryPreview, contentID: Int64,
        loadImage: @escaping (Int64) throws -> PasteboardImage?,
        onPixelSize: ((PixelSize) -> Void)? = nil
    ) {
        shownContentID = contentID
        layer?.contents = nil
        shownColor = nil
        layer?.borderColor = NSColor.separatorColor.cgColor
        switch preview {
        case .none:
            layer?.backgroundColor = nil
        case .color(let swatch):
            shownColor = preview
            apply(swatch)
            setAccessibilityLabel("Farbe \(swatch.hex)")
        case .image:
            layer?.backgroundColor = NSColor.tertiarySystemFill.cgColor
            setAccessibilityLabel("Bildvorschau")
            showImage(contentID: contentID, loadImage: loadImage, onPixelSize: onPixelSize)
        }
    }

    private func apply(_ swatch: ColorSwatch) {
        let color = NSColor(
            srgbRed: swatch.red, green: swatch.green, blue: swatch.blue, alpha: swatch.alpha)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = color.cgColor
        }
    }

    private func showImage(
        contentID: Int64, loadImage: @escaping (Int64) throws -> PasteboardImage?,
        onPixelSize: ((PixelSize) -> Void)?
    ) {
        let cache = ThumbnailCache.shared
        if let ready = cache.cached(contentID: contentID, maxPixel: maxPixel) {
            display(ready, onPixelSize: onPixelSize)
            return
        }
        // The loader only reads the encoded bytes from the database, which is safe off the main
        // thread; the cache decodes them at low priority.
        nonisolated(unsafe) let load = loadImage
        let maxPixel = maxPixel
        Task { [weak self] in
            let made = await cache.thumbnail(contentID: contentID, maxPixel: maxPixel) {
                try load(contentID)?.data
            }
            guard let self, shownContentID == contentID, let made else { return }
            display(made, onPixelSize: onPixelSize)
        }
    }

    private func display(_ thumbnail: Thumbnail, onPixelSize: ((PixelSize) -> Void)?) {
        layer?.contents = thumbnail.image
        onPixelSize?(thumbnail.originalSize)
    }
}
