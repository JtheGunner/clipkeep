import Foundation

/// The app that was in front when the palette opened, and that should receive the paste.
public struct PasteTarget: Equatable, Sendable {
    public let processID: Int32
    public let bundleID: String?

    public init(processID: Int32, bundleID: String?) {
        self.processID = processID
        self.bundleID = bundleID
    }
}

/// Why an entry was only copied instead of pasted.
public enum PasteFallbackReason: Equatable, Sendable {
    /// The Accessibility permission, which posting Command+V needs, is not granted.
    case accessibilityMissing
    /// No other app was in front when the palette opened.
    case noTargetApp
    /// The previous app could not be brought back to the front.
    case focusNotReturned
}

public enum PasteOutcome: Equatable, Sendable {
    case pasted
    case copiedOnly(PasteFallbackReason)
    case copyFailed
}

/// What a paste puts on the pasteboard.
public enum PasteContent: Equatable, Sendable {
    case text(String)
    /// Text with the rich flavours (RTF, HTML) it was copied with.
    case richText(String, [String: Data])
    case image(PasteboardImage)
}

/// The parts of a paste that touch the system, replaceable in tests.
@MainActor
public protocol PasteSystem {
    var isAccessibilityGranted: Bool { get }
    /// Gives the target the focus and returns once it is in front, or false if it did not get there.
    func activate(_ target: PasteTarget) async -> Bool
    /// Posts Command+V to the app in front.
    func sendPaste()
}

/// Puts an entry on the pasteboard, returns the focus to the previous app and pastes it there.
/// Without the Accessibility permission, or without a target, the entry is only copied.
@MainActor
public final class PasteCoordinator {
    private let writer: OwnCopyWriter
    private let system: any PasteSystem
    private let restoreDelay: Duration
    private let sleep: @MainActor (Duration) async -> Void

    /// The restore delay is how long the target app gets to read the pasteboard before the
    /// previous content is put back.
    public init(
        writer: OwnCopyWriter, system: any PasteSystem,
        restoreDelay: Duration = .milliseconds(400),
        sleep: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.writer = writer
        self.system = system
        self.restoreDelay = restoreDelay
        self.sleep = sleep
    }

    @discardableResult
    public func paste(
        _ text: String, into target: PasteTarget?, restorePrevious: Bool
    ) async -> PasteOutcome {
        await paste(.text(text), into: target, restorePrevious: restorePrevious)
    }

    @discardableResult
    public func paste(
        _ content: PasteContent, into target: PasteTarget?, restorePrevious: Bool
    ) async -> PasteOutcome {
        let backup = restorePrevious ? writer.backup() : nil
        let copied =
            switch content {
            case .text(let text): writer.copy(text)
            case .richText(let text, let flavours): writer.copy(text, flavours: flavours)
            case .image(let image): writer.copyImage(image)
            }
        guard copied else { return .copyFailed }
        let ownChangeCount = writer.changeCount
        guard system.isAccessibilityGranted else { return .copiedOnly(.accessibilityMissing) }
        guard let target else { return .copiedOnly(.noTargetApp) }
        guard await system.activate(target) else { return .copiedOnly(.focusNotReturned) }
        system.sendPaste()
        if let backup {
            // A rich paste is bigger for the target to read, so it gets longer before the
            // previous clipboard returns.
            if case .richText(_, let flavours) = content, !flavours.isEmpty {
                await sleep(restoreDelay * 2)
            } else {
                await sleep(restoreDelay)
            }
            writer.restore(backup, ifChangeCountIs: ownChangeCount)
        }
        return .pasted
    }
}
