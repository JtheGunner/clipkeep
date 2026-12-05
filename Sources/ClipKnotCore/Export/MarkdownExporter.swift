import Foundation

/// What to export.
public enum ExportScope: Sendable, Equatable {
    case session(Int64)
    case day(Date)
    case topic(Int64)
}

public struct MarkdownDocument: Sendable, Equatable {
    /// kebab-case, ends in `.md`.
    public let fileName: String
    public let text: String
    public let entryCount: Int
    /// Entries left out because they hold or stand for a secret.
    public let withheldSecrets: Int
}

/// Writes sessions as readable Markdown: one section per session, one block per copy with time,
/// source and content. A day export holds only the copies of that day. Secrets never leave the
/// app: a parked secret and any text the detector still flags appear as a reference line only.
public struct MarkdownExporter: Sendable {
    static let secretLine = "_Secret – gesichert, Wert nicht exportiert_"

    private let database: Database
    private let calendar: Calendar
    private let detector: SecretDetector

    public init(
        database: Database, calendar: Calendar = .current,
        detector: SecretDetector = SecretDetector()
    ) {
        self.database = database
        self.calendar = calendar
        self.detector = detector
    }

    private struct Selection {
        let title: String
        let baseName: String
        let sessions: [SessionSummary]
        /// Set for a day: only the copies from its start up to the next day are exported.
        var day: Range<Date>?
    }

    private struct Block {
        let time: Date
        let kind: String
        let text: String
        let app: String?
        let window: String?
        let url: String?
    }

    /// Nil when the scope has no sessions with entries.
    public func export(_ scope: ExportScope) throws -> MarkdownDocument? {
        let selection = try resolve(scope)
        guard !selection.sessions.isEmpty else { return nil }
        var lines = ["# \(selection.title)", ""]
        var count = 0
        var withheld = 0
        for session in selection.sessions {
            let blocks = try blocks(of: session.id, in: selection.day)
            guard let first = blocks.first, let last = blocks.last else { continue }
            // A day export may hold only part of a session, so its heading spans those copies.
            let (start, end) =
                selection.day == nil
                ? (session.startedAt, session.endedAt) : (first.time, last.time)
            lines.append("## \(heading(of: session, from: start, to: end))")
            lines.append("")
            for block in blocks {
                count += 1
                let isSecret = block.kind == ContentKind.secret.rawValue
                // Texts and sources are scanned again here: older rows or newer detector rules
                // may catch what the capture did not.
                let source = [block.window, block.url].compactMap { $0 }.joined(separator: " ")
                let leaked =
                    !isSecret
                    && (detector.containsSecret(in: block.text)
                        || detector.containsSecret(in: source))
                if isSecret || leaked { withheld += 1 }
                lines += render(block, withhold: isSecret || leaked)
            }
        }
        guard count > 0 else { return nil }
        return MarkdownDocument(
            fileName: selection.baseName + ".md", text: lines.joined(separator: "\n"),
            entryCount: count,
            withheldSecrets: withheld)
    }

    /// Saves into `directory` without replacing a file that is already there.
    @discardableResult
    public static func write(_ document: MarkdownDocument, to directory: URL) throws -> URL {
        guard document.fileName.hasSuffix(".md") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let base = String(document.fileName.dropLast(3))
        var number = 1
        while true {
            let name = number == 1 ? document.fileName : "\(base)-\(number).md"
            let target = directory.appendingPathComponent(name)
            // Created exclusively and private from the first moment, even in a shared folder.
            let descriptor = open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
            if descriptor < 0 {
                if errno == EEXIST {
                    number += 1
                    continue
                }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            do {
                try handle.write(contentsOf: Data(document.text.utf8))
                try handle.close()
            } catch {
                try? FileManager.default.removeItem(at: target)
                throw error
            }
            return target
        }
    }

    // MARK: - Scope

    private func resolve(_ scope: ExportScope) throws -> Selection {
        let format = ClipboardFormat(calendar: calendar)
        let service = SessionService(database: database)
        switch scope {
        case .session(let id):
            let sessions = try service.sessions(ids: [id])
            let start = sessions.first?.startedAt ?? Date()
            return Selection(
                title: "Session \(format.dateTime(start))",
                baseName: "clipknot-session-\(stamp(start, "yyyy-MM-dd-HHmm"))",
                sessions: sessions)
        case .day(let date):
            let start = calendar.startOfDay(for: date)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            let ids: [Int64] = try database.read { connection in
                try connection.query(
                    """
                    SELECT DISTINCT e.session_id
                    FROM copy_events e JOIN contents c ON c.id = e.content_id
                    WHERE e.copied_at >= ? AND e.copied_at < ? AND e.session_id IS NOT NULL
                        AND c.deleted_at IS NULL
                    """,
                    [SQLValue(start), SQLValue(end)]
                ) { $0.int(0) }
            }
            return Selection(
                title: "Zwischenablage \(format.dayTitle(start, relativeTo: false))",
                baseName: "clipknot-\(stamp(start, "yyyy-MM-dd"))",
                sessions: try service.sessions(ids: ids), day: start..<end)
        case .topic(let id):
            let label: String? = try database.read { connection in
                try connection.query("SELECT label FROM topics WHERE id = ?", [.int(id)]) {
                    $0.text(0)
                }.first
            }
            guard let label else { return Selection(title: "", baseName: "", sessions: []) }
            let ids = try TopicService(database: database).sessionIDs(inTopic: id)
            return Selection(
                title: "Thema: \(Self.oneLine(label))",
                baseName: "clipknot-thema-\(Self.slug(label))",
                sessions: try service.sessions(ids: ids))
        }
    }

    private func stamp(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    /// Lower-case ASCII words joined by hyphens; "thema" if nothing is left.
    static func slug(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .lowercased()
        var result = ""
        for scalar in folded.unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
            } else if !result.hasSuffix("-") {
                result += "-"
            }
        }
        let trimmed = String(
            result.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(40)
        )
        .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "thema" : trimmed
    }

    // MARK: - Content

    private func heading(of session: SessionSummary, from start: Date, to end: Date) -> String {
        let format = ClipboardFormat(calendar: calendar)
        var heading = "\(format.dateTime(start)) – \(format.time(end))"
        let sources = format.sessionSubtitle(session)
        if !sources.isEmpty { heading += " · \(Self.oneLine(sources))" }
        return heading
    }

    private func blocks(of sessionID: Int64, in day: Range<Date>?) throws -> [Block] {
        // Without a day the bounds are open, so every copy of the session passes.
        let earliest = day?.lowerBound.timeIntervalSince1970 ?? -Double.infinity
        let latest = day?.upperBound.timeIntervalSince1970 ?? Double.infinity
        return try database.read { connection in
            try connection.query(
                """
                SELECT e.copied_at, c.kind, c.text, e.app_name, e.window_title, e.url
                FROM copy_events e JOIN contents c ON c.id = e.content_id
                WHERE e.session_id = ? AND c.deleted_at IS NULL
                    AND e.copied_at >= ? AND e.copied_at < ?
                ORDER BY e.copied_at, e.id
                """,
                [.int(sessionID), .double(earliest), .double(latest)]
            ) {
                Block(
                    time: Date(timeIntervalSince1970: $0.double(0)), kind: $0.text(1),
                    text: $0.text(2), app: $0.optionalText(3), window: $0.optionalText(4),
                    url: $0.optionalText(5))
            }
        }
    }

    private func render(_ block: Block, withhold: Bool) -> [String] {
        let format = ClipboardFormat(calendar: calendar)
        var title = "### \(format.time(block.time))"
        if let app = block.app { title += " · \(Self.oneLine(app))" }
        title += " · \(PaletteRow.typeName(block.kind))"
        var lines = [title, ""]
        // A withheld entry shows no source either: its window title may hold the secret too.
        let source = [block.window, block.url].compactMap { $0 }.map(Self.oneLine)
            .filter { !$0.isEmpty }
        if !withhold, !source.isEmpty { lines += ["> " + source.joined(separator: " · "), ""] }
        if withhold {
            lines += [Self.secretLine, ""]
        } else {
            let fence = String(
                repeating: "`", count: max(3, Self.longestBacktickRun(block.text) + 1))
            let language = block.kind == ContentKind.json.rawValue ? "json" : "text"
            lines += ["\(fence)\(language)", block.text, fence, ""]
        }
        return lines
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func longestBacktickRun(_ text: String) -> Int {
        var longest = 0
        var current = 0
        for character in text {
            current = character == "`" ? current + 1 : 0
            longest = max(longest, current)
        }
        return longest
    }
}
