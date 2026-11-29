import Foundation
import os

/// Runs text recognition away from capture and the main thread: one image at a time, at low
/// priority, on its own serial queue.
public final class ImageTextWorker: @unchecked Sendable {
    private static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "image-text")

    private let indexer: ImageTextIndexer
    private let batchSize: Int
    private let queue = DispatchQueue(
        label: "\(AppInfo.bundleIdentifier).image-text", qos: .utility)

    public init(indexer: ImageTextIndexer, batchSize: Int = 5) {
        self.indexer = indexer
        self.batchSize = batchSize
    }

    /// Recognises one stored image soon. Does nothing for an entry that was recognised already.
    public func schedule(contentID: Int64) {
        queue.async { [indexer] in
            do {
                try indexer.index(contentID: contentID)
            } catch {
                Self.logger.error(
                    "Indexing an image failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Recognises the images that wait for it, batch by batch, after `delay`. Stops when none
    /// are left or recognition is switched off.
    public func startBackfill(after delay: Duration = .seconds(30)) {
        let work: @Sendable () -> Void = { [indexer, batchSize] in
            do {
                try indexer.clearIfDisabled()
                while try indexer.indexPending(limit: batchSize) > 0 {}
            } catch {
                Self.logger.error(
                    "Indexing the stored images failed: \(String(describing: error), privacy: .public)"
                )
            }
        }
        if delay > .zero {
            let seconds =
                Double(delay.components.seconds)
                + Double(delay.components.attoseconds) / 1e18
            queue.asyncAfter(deadline: .now() + seconds, execute: work)
        } else {
            queue.async(execute: work)
        }
    }

    /// Returns once everything scheduled so far has run. For tests.
    public func waitUntilIdle() {
        queue.sync {}
    }
}
