import Foundation

/// Thumbnails of stored images, made off the main thread and kept in memory. A row asks for its
/// thumbnail and gets it later; the palette never waits for an image to decode.
public final class ThumbnailCache: @unchecked Sendable {
    /// The cache the palette and the clipboard history window share.
    public static let shared = ThumbnailCache()

    private struct Key: Hashable {
        let contentID: Int64
        let maxPixel: Int
    }

    private let lock = NSLock()
    private var thumbnails: [Key: Thumbnail] = [:]
    private var order: [Key] = []
    private var inFlight: [Key: Task<Thumbnail?, Never>] = [:]
    private let capacity: Int

    public init(capacity: Int = 200) {
        self.capacity = max(capacity, 1)
    }

    /// The thumbnail when it is already made.
    public func cached(contentID: Int64, maxPixel: Int) -> Thumbnail? {
        lock.withLock { thumbnails[Key(contentID: contentID, maxPixel: maxPixel)] }
    }

    /// The thumbnail of an image, made at low priority; the bytes come from `loadData`. Asking
    /// again while it is being made waits for the same work. Nil when the entry holds no readable
    /// image.
    public func thumbnail(
        contentID: Int64, maxPixel: Int, loadData: @escaping @Sendable () throws -> Data?
    ) async -> Thumbnail? {
        let key = Key(contentID: contentID, maxPixel: maxPixel)
        let task: Task<Thumbnail?, Never> = lock.withLock {
            if let hit = thumbnails[key] { return Task { hit } }
            if let running = inFlight[key] { return running }
            let started = Task.detached(priority: .utility) { [self] in
                let made = (try? loadData()).flatMap {
                    ImageThumbnailer.thumbnail(of: $0, maxPixel: maxPixel)
                }
                finish(key, made)
                return made
            }
            inFlight[key] = started
            return started
        }
        return await task.value
    }

    private func finish(_ key: Key, _ made: Thumbnail?) {
        lock.withLock {
            inFlight[key] = nil
            guard let made else { return }
            thumbnails[key] = made
            order.append(key)
            if order.count > capacity { thumbnails[order.removeFirst()] = nil }
        }
    }
}
