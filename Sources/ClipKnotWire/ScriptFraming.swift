import Foundation

/// Newline-delimited JSON framing: one JSON object per message, terminated by `\n`.
public enum ScriptFraming {
    /// Room for the JSON envelope around a maximum-size text payload.
    static let envelopeAllowanceBytes = 4096

    public static let maximumMessageBytes = ScriptLimits.maximumTextBytes + envelopeAllowanceBytes

    public enum FramingError: Error, Equatable {
        case messageTooLarge
    }

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        var data = try encoder.encode(value)
        guard data.count <= maximumMessageBytes else { throw FramingError.messageTooLarge }
        data.append(UInt8(ascii: "\n"))
        return data
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        // One extra byte is allowed for the terminating newline.
        guard data.count <= maximumMessageBytes + 1 else { throw FramingError.messageTooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(type, from: data)
    }
}
