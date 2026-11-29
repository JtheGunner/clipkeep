import Foundation
import ImageIO
import Vision

struct ImageTooLarge: Error {}

/// Reads the text of an image. Implementations return the lines in reading order.
public protocol TextRecognizing: Sendable {
    func recognizeLines(in image: PasteboardImage) throws -> [String]
}

/// Text recognition with the Vision framework. It runs on the device, with no network and no
/// model download. The language correction is off: it would "fix" tokens into words, which also
/// hides secrets from the detector that runs on the result.
public struct VisionTextRecognizer: TextRecognizing {
    private static let preferredLanguages = ["de-DE", "en-US"]

    /// Images with more pixels are refused: decoding one needs memory in proportion to its pixel
    /// count, not its byte size, and a small file can claim a huge canvas.
    private let maximumPixels: Int

    public init(maximumPixels: Int = 50_000_000) {
        self.maximumPixels = maximumPixels
    }

    public func recognizeLines(in image: PasteboardImage) throws -> [String] {
        try checkPixelCount(of: image.data)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        if let supported = try? request.supportedRecognitionLanguages() {
            let languages = Self.preferredLanguages.filter(supported.contains)
            if !languages.isEmpty { request.recognitionLanguages = languages }
        }
        try VNImageRequestHandler(data: image.data, options: [:]).perform([request])
        let pieces = (request.results ?? []).compactMap { observation -> Piece? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return Piece(text: text, box: observation.boundingBox)
        }
        return Self.lines(from: pieces)
    }

    /// Reads the size from the header, without decoding the image.
    private func checkPixelCount(of data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw ImageTooLarge() }
        guard width > 0, height > 0, width <= maximumPixels / height else { throw ImageTooLarge() }
    }

    struct Piece: Equatable {
        let text: String
        /// Normalised, with the origin in the lower left corner.
        let box: CGRect
    }

    /// Groups the pieces into rows from top to bottom and orders each row from left to right,
    /// because Vision returns its observations in no reading order.
    static func lines(from pieces: [Piece]) -> [String] {
        var rows: [[Piece]] = []
        for piece in pieces.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let first = rows.last?.first,
                abs(first.box.midY - piece.box.midY) < min(first.box.height, piece.box.height) / 2
            {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
        }
    }
}
