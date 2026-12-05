import AppKit

/// Puts text on the pasteboard on behalf of ClipKnot. The copy carries a marker type, so the
/// capture pipeline recognises it as its own and does not store it a second time.
public struct OwnCopyWriter: @unchecked Sendable {
    public static let markerType = "li.wuermli.clipknot.OwnCopy"
    private static let concealedType = "org.nspasteboard.ConcealedType"

    private let pasteboard: NSPasteboard
    private let detector: SecretDetector

    public init(pasteboard: NSPasteboard = .general, detector: SecretDetector = SecretDetector()) {
        self.pasteboard = pasteboard
        self.detector = detector
    }

    /// Puts text on the pasteboard, with its rich flavours when there are any. Every type is
    /// declared in one step: only that call changes the pasteboard's change count, so a poll can
    /// never see the text without the marker. A flavour that cannot be written does not fail the
    /// copy; the plain text is still there.
    @discardableResult
    public func copy(_ text: String, flavours: [String: Data] = [:]) -> Bool {
        let marker = NSPasteboard.PasteboardType(Self.markerType)
        let extra = flavours.keys.sorted().map { NSPasteboard.PasteboardType(rawValue: $0) }
        pasteboard.declareTypes([.string, marker] + extra, owner: nil)
        pasteboard.setData(Data(), forType: marker)
        for type in extra { pasteboard.setData(flavours[type.rawValue], forType: type) }
        return pasteboard.setString(text, forType: .string)
    }

    /// Puts an image on the pasteboard in the format it was captured in, with the same marker as
    /// a text copy. The type and the marker are declared in one step for the same reason.
    @discardableResult
    public func copyImage(_ image: PasteboardImage) -> Bool {
        let marker = NSPasteboard.PasteboardType(Self.markerType)
        let type: NSPasteboard.PasteboardType = image.format == .png ? .png : .tiff
        pasteboard.declareTypes([type, marker], owner: nil)
        pasteboard.setData(Data(), forType: marker)
        return pasteboard.setData(image.data, forType: type)
    }

    /// The pasteboard's change count; it grows with every write by any app.
    public var changeCount: Int { pasteboard.changeCount }

    /// Pasteboard types whose content is never backed up: every marker the capture pipeline
    /// treats as concealed or transient, derived from CaptureConfiguration.markerTypes so the
    /// two cannot drift apart. Auto-generated markers are deliberately left out: that content is
    /// merely not worth keeping in the clipboard history, not secret, so restoring it is harmless.
    static let noBackupTypes: Set<String> = Set(
        CaptureConfiguration.markerTypes.filter { $0.value == .concealed || $0.value == .transient }
            .keys)

    /// Whether any of the types is a concealed or transient marker. The one check shared by the
    /// backup and by everything else that reads the clipboard text on the user's behalf.
    static func hasNoBackupMarker(in types: [NSPasteboard.PasteboardType]) -> Bool {
        types.contains { noBackupTypes.contains($0.rawValue) }
    }

    /// The clipboard text, or nil when it is absent, marked concealed or transient, or flagged
    /// by the secret detector: text that must not be shown or copied along quietly.
    public static func shareableText(
        on pasteboard: NSPasteboard = .general, detector: SecretDetector = SecretDetector()
    ) -> String? {
        let items = pasteboard.pasteboardItems ?? []
        guard !items.contains(where: { hasNoBackupMarker(in: $0.types) }),
            let text = pasteboard.string(forType: .string),
            !detector.containsSecret(in: text)
        else { return nil }
        return text
    }

    /// Remembers every type of every item currently on the pasteboard. A pasteboard holding
    /// concealed or transient content (a password manager's copy, a ClipKnot secret) is not
    /// backed up at all: restoring it would expose the secret as a normal item and defeat its
    /// expiry. The same goes for text the capture pipeline's secret detector flags, even without
    /// a marker. The backup is then empty, so a restore leaves an empty pasteboard. A secret
    /// recognisable only by its source app (an ignored app) is not detected here.
    public func backup() -> ClipboardBackup {
        let current = pasteboard.pasteboardItems ?? []
        let carriesSecret = current.contains { item in
            if Self.hasNoBackupMarker(in: item.types) { return true }
            return item.types.contains { type in
                guard let data = item.data(forType: type),
                    let text = String(data: data, encoding: .utf8)
                else { return false }
                return detector.containsSecret(in: text)
            }
        }
        guard !carriesSecret else { return ClipboardBackup(items: []) }
        let items = current.map { item in
            item.types.reduce(into: [String: Data]()) { result, type in
                result[type.rawValue] = item.data(forType: type)
            }
        }
        return ClipboardBackup(items: items)
    }

    /// Puts a backup back, marked as ClipKnot's own so it is not captured, but only while the
    /// pasteboard still has the content from the given change count: something copied in the
    /// meantime is never overwritten. Returns whether the backup was restored.
    @discardableResult
    public func restore(_ backup: ClipboardBackup, ifChangeCountIs count: Int) -> Bool {
        guard pasteboard.changeCount == count else { return false }
        let marker = NSPasteboard.PasteboardType(Self.markerType)
        pasteboard.clearContents()
        guard !backup.isEmpty else { return true }
        let items = backup.items.map { entries in
            let item = NSPasteboardItem()
            for (type, data) in entries {
                item.setData(data, forType: NSPasteboard.PasteboardType(type))
            }
            item.setData(Data(), forType: marker)
            return item
        }
        return pasteboard.writeObjects(items)
    }

    /// Puts a secret on the pasteboard: marked as concealed and transient so clipboard managers
    /// skip it, kept off Universal Clipboard, and removed again after `clearAfter` seconds unless
    /// something else was copied in the meantime.
    @discardableResult
    public func copySecret(_ text: String, clearAfter: TimeInterval = 60) -> Bool {
        let marker = NSPasteboard.PasteboardType(Self.markerType)
        let concealed = NSPasteboard.PasteboardType(Self.concealedType)
        let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        // The text goes last, so a poll between the steps never sees it without its markers.
        for type in [marker, concealed, transient] { pasteboard.setData(Data(), forType: type) }
        guard pasteboard.setString(text, forType: .string) else { return false }
        let count = pasteboard.changeCount
        let pasteboard = pasteboard
        DispatchQueue.main.asyncAfter(deadline: .now() + clearAfter) {
            if pasteboard.changeCount == count { pasteboard.clearContents() }
        }
        return true
    }

    /// Empties the pasteboard at once if it still holds a `copySecret` value, for the app to call
    /// when it quits: the timer of `copySecret` ends with the process. The value is recognised by
    /// carrying both the own marker and the concealed marker, which only `copySecret` writes
    /// together, so any other content stays. Only a regular termination gets here: after SIGTERM,
    /// a force quit or a crash the secret stays on the clipboard.
    public func clearSecret() {
        let types = Set(pasteboard.types?.map(\.rawValue) ?? [])
        guard types.isSuperset(of: [Self.markerType, Self.concealedType]) else { return }
        pasteboard.clearContents()
    }
}
