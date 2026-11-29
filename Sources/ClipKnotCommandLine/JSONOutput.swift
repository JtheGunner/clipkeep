import ClipKnotWire
import Foundation

/// The JSON the tool prints for `--json`. It is the tool's own documented format and does not
/// depend on how the app and the tool talk to each other.
///
/// - `search`: `{"entries":[{"copiedAt":"…","id":1,"kind":"text","preview":"…"}]}`, dates as
///   ISO 8601 UTC like the plain output.
/// - `get`: `{"text":"…"}`
/// - `add`: `{"duplicate":false,"id":7}` or `{"reason":"…","stored":false}`
/// - `copy`: `{"copied":true}`
/// - `filters`: `{"filters":["…"]}`
/// - failure: `{"error":"secret","message":"…"}`
///
/// Keys are sorted, so the output is byte for byte stable. JSON string escaping covers the C0
/// control characters only.
func jsonText(for reply: ScriptReply) -> String? {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let data: Data?
    switch reply {
    case .entries(let entries):
        let formatter = ISO8601DateFormatter()
        data = try? encoder.encode(
            Entries(
                entries: entries.map {
                    Entry(
                        copiedAt: formatter.string(from: $0.copiedAt), id: $0.id, kind: $0.kind,
                        preview: $0.preview)
                }))
    case .text(let text):
        data = try? encoder.encode(Text(text: text))
    case .added(let id, let isDuplicate):
        data = try? encoder.encode(Added(duplicate: isDuplicate, id: id))
    case .notStored(let reason):
        data = try? encoder.encode(NotStored(reason: reason, stored: false))
    case .copied:
        data = try? encoder.encode(Copied(copied: true))
    case .filters(let names):
        data = try? encoder.encode(Filters(filters: names))
    case .failure(let code):
        data = try? encoder.encode(Failure(error: code.rawValue, message: code.message))
    }
    return data.map { String(decoding: $0, as: UTF8.self) + "\n" }
}

private struct Entry: Encodable {
    let copiedAt: String
    let id: Int64
    let kind: String
    let preview: String
}

private struct Entries: Encodable { let entries: [Entry] }
private struct Text: Encodable { let text: String }
private struct Added: Encodable {
    let duplicate: Bool
    let id: Int64
}
private struct NotStored: Encodable {
    let reason: String
    let stored: Bool
}
private struct Copied: Encodable { let copied: Bool }
private struct Filters: Encodable { let filters: [String] }
private struct Failure: Encodable {
    let error: String
    let message: String
}
