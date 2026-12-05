import Foundation

/// One text waiting in the paste queue. The id tells two equal texts apart, so completing a
/// paste removes exactly the entry that was pasted even if the queue changed meanwhile.
public struct QueueEntry: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let text: String

    public init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }
}

/// The texts to paste one after another, for example to fill the fields of a form. In sequence
/// mode every new copy is appended. Held in memory only: a queue is a working list, not clipboard history.
/// Safe to use from any thread.
public final class PasteQueue: @unchecked Sendable {
    /// Upper bound, so a forgotten sequence mode cannot grow the queue without limit.
    public static let maximumEntries = 100

    private let lock = NSLock()
    private var queued: [QueueEntry] = []
    private var sequenceMode = false

    public init() {}

    public var isSequenceMode: Bool { lock.withLock { sequenceMode } }
    public var entries: [QueueEntry] { lock.withLock { queued } }
    public var count: Int { lock.withLock { queued.count } }

    /// Turning the mode off keeps what is queued; `clear` empties the queue.
    public func setSequenceMode(_ value: Bool) {
        lock.withLock { sequenceMode = value }
    }

    /// Appends the text at the end. False when the queue is full.
    @discardableResult
    public func append(_ text: String) -> Bool {
        lock.withLock { appendLocked(text) }
    }

    /// Appends a new copy, but only in sequence mode. False when nothing was appended.
    @discardableResult
    public func appendCopy(_ text: String) -> Bool {
        lock.withLock { sequenceMode && appendLocked(text) }
    }

    private func appendLocked(_ text: String) -> Bool {
        guard queued.count < Self.maximumEntries else { return false }
        queued.append(QueueEntry(text: text))
        return true
    }

    /// The entry that is pasted next, without removing it.
    public var next: QueueEntry? { lock.withLock { queued.first } }

    /// Removes the entry once it was pasted. Does nothing when it is gone already, for example
    /// because the queue was cleared while the paste was running.
    public func complete(_ entry: QueueEntry) {
        lock.withLock { queued.removeAll { $0.id == entry.id } }
    }

    /// Moves the entry at `index` by `offset` places (negative is towards the front). Returns
    /// the new index, or nil when `index` is out of range. The move stops at either end.
    @discardableResult
    public func move(at index: Int, by offset: Int) -> Int? {
        lock.withLock {
            guard queued.indices.contains(index) else { return nil }
            let target = min(max(index + offset, 0), queued.count - 1)
            queued.insert(queued.remove(at: index), at: target)
            return target
        }
    }

    /// Removes the entry at `index`. False when `index` is out of range.
    @discardableResult
    public func remove(at index: Int) -> Bool {
        lock.withLock {
            guard queued.indices.contains(index) else { return false }
            queued.remove(at: index)
            return true
        }
    }

    public func clear() {
        lock.withLock { queued.removeAll() }
    }
}

public enum QueuePasteResult: Equatable, Sendable {
    case queueEmpty
    /// The previous paste is still running; a second one would race for the pasteboard.
    case busy
    /// The entry was handed over; `remaining` counts what is still queued.
    case handled(PasteOutcome, remaining: Int)
}

/// Pastes the next queued entry and moves the queue forward.
@MainActor
public final class QueuePaster {
    private let queue: PasteQueue
    private let coordinator: PasteCoordinator
    private var isPasting = false

    public init(queue: PasteQueue, coordinator: PasteCoordinator) {
        self.queue = queue
        self.coordinator = coordinator
    }

    /// The queue advances once the entry reached the pasteboard, also when it was only copied
    /// (the user then pastes it by hand); a failed copy leaves it in place for another try.
    public func pasteNext(into target: PasteTarget?, restorePrevious: Bool) async
        -> QueuePasteResult
    {
        guard !isPasting else { return .busy }
        guard let entry = queue.next else { return .queueEmpty }
        isPasting = true
        defer { isPasting = false }
        let outcome = await coordinator.paste(
            entry.text, into: target, restorePrevious: restorePrevious)
        if outcome != .copyFailed { queue.complete(entry) }
        return .handled(outcome, remaining: queue.count)
    }
}

/// The queue as palette rows, in paste order. The query is ignored: the order matters here.
public struct PasteQueueSource: PaletteSource {
    private let queue: PasteQueue

    public init(queue: PasteQueue) {
        self.queue = queue
    }

    public func rows(for query: String, now: Date) throws -> [PaletteRow] {
        queue.entries.enumerated().map {
            PaletteRow(queuedText: $0.element.text, position: $0.offset)
        }
    }
}
