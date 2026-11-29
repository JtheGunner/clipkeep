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
        data.append(UInt8(ascii: "\n"))
        guard data.count <= maximumMessageBytes else { throw FramingError.messageTooLarge }
        return data
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        // The limit counts the whole message, including the terminating newline.
        guard data.count <= maximumMessageBytes else { throw FramingError.messageTooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(type, from: data)
    }
}
