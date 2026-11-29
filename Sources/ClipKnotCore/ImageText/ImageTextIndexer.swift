import Foundation
import os

/// Where an image stands in text recognition. Stored in `contents.image_text_state`.
public enum ImageTextState: Int, Sendable {
    /// Not recognised yet.
    case pending = 0
    /// Recognised; the text, possibly empty, is stored and searchable.
    case done = 1
    /// Recognised, but the text was kept out of the database: it holds a secret or matches an
    /// ignore rule of the user.
    case withheld = 2
    /// Recognition failed; it is tried again up to `ImageTextIndexer.maximumAttempts` times.
    case failed = 3
}

/// Recognises the text in stored images and makes it searchable. The text goes into
/// `contents.image_text` and, folded, into `contents.search_text` in one UPDATE, so the full-text
/// index follows through its trigger. Nothing else may rebuild `search_text` from `text` alone.
///
/// A job holds no database connection while the recognition runs. The result is written only if
/// the row still has the same id, hash and kind (ids can be reused after a delete) and the
/// recognition was not switched off in the meantime.
public struct ImageTextIndexer: Sendable {
    public static let maximumAttempts = 3
    static let maximumTextLength = 20_000
    private static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "image-text")

    private let database: Database
    private let recognizer: any TextRecognizing
    public let control: ImageTextControl
    private let textGuard: ImageTextGuard

    public init(
        database: Database, recognizer: any TextRecognizing, control: ImageTextControl,
        textGuard: ImageTextGuard = ImageTextGuard()
    ) {
        self.database = database
        self.recognizer = recognizer
        self.control = control
        self.textGuard = textGuard
    }

    private struct Job {
        let id: Int64
        let hash: String
        let label: String
        let data: Data
    }

    /// Recognises one image. Returns the state it was written in, or nil when there was nothing
    /// to do: recognition is off, the entry is not an image, it was recognised already or deleted,
    /// or the world changed while the recognition ran.
    @discardableResult
    public func index(contentID: Int64) throws -> ImageTextState? {
        guard control.isEnabled else { return nil }
        let generation = control.generation
        guard let job = try loadJob(contentID) else { return nil }
        // Counted before anything else runs: a crash inside Vision leaves this attempt behind, so
        // an image that kills the process is given up after `maximumAttempts` starts, and every
        // path that ends in the failed state has used one attempt.
        guard try markAttempt(job, generation: generation) else { return nil }
        guard let image = PasteboardImage(detecting: job.data) else {
            return try write(job, state: .failed, text: nil, generation: generation)
        }
        let lines: [String]
        do {
            lines = try recognizer.recognizeLines(in: image)
        } catch {
            Self.logger.error(
                "Recognising an image failed: \(String(describing: error), privacy: .public)")
            return try write(job, state: .failed, text: nil, generation: generation)
        }
        switch textGuard.evaluate(lines: lines) {
        case .withheld:
            return try write(job, state: .withheld, text: nil, generation: generation)
        case .allowed(let text):
            return try write(
                job, state: .done, text: String(text.prefix(Self.maximumTextLength)),
                generation: generation)
        }
    }

    /// Works through up to `limit` images that still wait for recognition, newest first. Returns
    /// how many were written; zero means there is nothing left to do (or recognition is off).
    @discardableResult
    public func indexPending(limit: Int = 20) throws -> Int {
        guard control.isEnabled else { return 0 }
        let ids = try database.read { connection in
            try connection.query(
                """
                SELECT id FROM contents
                WHERE kind = 'image' AND deleted_at IS NULL
                    AND (image_text_state = 0
                        OR (image_text_state = 3 AND image_text_attempts < ?))
                ORDER BY id DESC LIMIT ?
                """,
                [.int(Int64(Self.maximumAttempts)), .int(Int64(limit))]
            ) { $0.int(0) }
        }
        var written = 0
        for id in ids {
            guard control.isEnabled else { break }
            let state = try autoreleasepool { try index(contentID: id) }
            if state != nil { written += 1 }
        }
        return written
    }

    /// Switches recognition on or off. Switching off also removes the recognised text from the
    /// database and the search index; switching on again recognises the images anew.
    public func setEnabled(_ value: Bool) throws {
        try control.setEnabled(value)
        if !value { try clearAll() }
    }

    /// Removes recognised text that a failed clear left behind while recognition is off.
    public func clearIfDisabled() throws {
        guard !control.isEnabled else { return }
        try clearAll()
    }

    private func markAttempt(_ job: Job, generation: Int) throws -> Bool {
        try database.write { connection in
            guard control.isEnabled, control.generation == generation else { return false }
            try connection.execute(
                """
                UPDATE contents SET image_text_state = 3, image_text_attempts = image_text_attempts + 1
                WHERE id = ? AND hash = ? AND kind = 'image'
                    AND (image_text_state = 0 OR image_text_state = 3)
                """,
                [.int(job.id), .text(job.hash)])
            return connection.changedRowCount > 0
        }
    }

    private func clearAll() throws {
        try database.write { connection in
            let rows = try connection.query(
                "SELECT id, text FROM contents WHERE kind = 'image' AND image_text_state != 0"
            ) { ($0.int(0), $0.text(1)) }
            for (id, label) in rows {
                try connection.execute(
                    """
                    UPDATE contents SET image_text = NULL, image_text_state = 0,
                        image_text_attempts = 0, search_text = ?
                    WHERE id = ?
                    """,
                    [.text(SearchText.fold(label)), .int(id)])
            }
        }
    }

    private func loadJob(_ contentID: Int64) throws -> Job? {
        try database.read { connection in
            try connection.query(
                """
                SELECT hash, text, image_data FROM contents
                WHERE id = ? AND kind = 'image' AND deleted_at IS NULL AND image_data IS NOT NULL
                    AND (image_text_state = 0
                        OR (image_text_state = 3 AND image_text_attempts < ?))
                """,
                [.int(contentID), .int(Int64(Self.maximumAttempts))]
            ) { Job(id: contentID, hash: $0.text(0), label: $0.text(1), data: $0.blob(2)) }.first
        }
    }

    private func write(
        _ job: Job, state: ImageTextState, text: String?, generation: Int
    ) throws -> ImageTextState? {
        try database.write { connection in
            // Checked inside the write: switching off clears the table in a write of its own, so
            // a result either lands before that clear or is dropped here.
            guard control.isEnabled, control.generation == generation else { return nil }
            let searchText: String
            if let text, !text.isEmpty {
                searchText = SearchText.fold(job.label) + " " + SearchText.fold(text)
            } else {
                searchText = SearchText.fold(job.label)
            }
            try connection.execute(
                """
                UPDATE contents SET image_text = ?, image_text_state = ?,
                    search_text = ?
                WHERE id = ? AND hash = ? AND kind = 'image'
                    AND (image_text_state = 0 OR image_text_state = 3)
                """,
                [
                    text.map { .text($0) } ?? .null, .int(Int64(state.rawValue)),
                    .text(searchText), .int(job.id), .text(job.hash),
                ])
            return connection.changedRowCount == 0 ? nil : state
        }
    }
}
