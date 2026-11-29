import AppKit
import Foundation

/// Reads an `NSPasteboard` (the general one by default). Reads are bracketed by `changeCount`, so
/// a copy that lands in the middle is never combined with the types of the previous one.
public struct SystemPasteboard: PasteboardReading, @unchecked Sendable {
    private let pasteboard: NSPasteboard

    public init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    public var changeCount: Int { pasteboard.changeCount }

    public func snapshot() -> PasteboardSnapshot? {
        let before = pasteboard.changeCount
        let types = Set((pasteboard.types ?? []).map(\.rawValue))
        // Content that will be skipped anyway is not even read into memory.
        guard CaptureConfiguration.skipReason(forTypes: types) == nil else {
            return pasteboard.changeCount == before
                ? PasteboardSnapshot(changeCount: before, types: types) : nil
        }
        let text = pasteboard.string(forType: .string)
        let urls = readURLs(fileURLsOnly: false).filter { !$0.isFileURL }.map(\.absoluteString)
        let filePaths = readURLs(fileURLsOnly: true).map(\.path)
        let colorHex = types.contains(PasteboardSnapshot.colorType) ? readColorHex() : nil
        let hasOtherContent = text?.isEmpty == false || !urls.isEmpty || !filePaths.isEmpty
        let image = hasOtherContent || colorHex != nil ? nil : readImage(types: types)
        let flavours = readFlavours(types: types, text: text)
        guard pasteboard.changeCount == before else { return nil }
        return PasteboardSnapshot(
            changeCount: before, types: types, text: text, urls: urls, filePaths: filePaths,
            colorHex: colorHex, image: image, flavours: flavours)
    }

    /// The rich flavours next to a text. They are not read for a long text, and a flavour over
    /// the size limit is dropped. Reading one has to load it whole first; the source app may
    /// have to render it for that.
    private func readFlavours(types: Set<String>, text: String?) -> [String: Data] {
        guard let text, !text.isEmpty, text.utf8.count <= RichFlavour.maximumTextBytes else {
            return [:]
        }
        var flavours: [String: Data] = [:]
        for type in RichFlavour.supportedTypes.sorted() where types.contains(type) {
            guard let data = pasteboard.data(forType: NSPasteboard.PasteboardType(type)),
                !data.isEmpty, data.count <= RichFlavour.maximumBytes
            else { continue }
            flavours[type] = data
        }
        return flavours
    }

    /// PNG is preferred; many apps offer TIFF only.
    private func readImage(types: Set<String>) -> PasteboardImage? {
        let candidates: [(NSPasteboard.PasteboardType, PasteboardImage.Format)] = [
            (.png, .png), (.tiff, .tiff),
        ]
        for (type, format) in candidates where types.contains(type.rawValue) {
            if let data = pasteboard.data(forType: type), !data.isEmpty {
                return PasteboardImage(data: data, format: format)
            }
        }
        return nil
    }

    private func readColorHex() -> String? {
        guard let color = (pasteboard.readObjects(forClasses: [NSColor.self]) as? [NSColor])?.first,
            let rgb = color.usingColorSpace(.sRGB)
        else { return nil }
        func component(_ value: CGFloat) -> Int { Int((value * 255).rounded()) }
        let hex = String(
            format: "#%02X%02X%02X", component(rgb.redComponent), component(rgb.greenComponent),
            component(rgb.blueComponent))
        return rgb.alphaComponent < 1
            ? hex + String(format: "%02X", component(rgb.alphaComponent)) : hex
    }

    private func readURLs(fileURLsOnly: Bool) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: fileURLsOnly]
        return pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }
}
