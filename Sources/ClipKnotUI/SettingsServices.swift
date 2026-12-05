import ClipKnotCore
import Foundation

/// The system's answer to ClipKnot showing notifications.
public enum NotificationPermission: Equatable, Sendable {
    case allowed
    case denied
    case notAsked
}

/// The collaborators of the settings area:the controls that hold each preference, plus the few
/// things only the app shell can do. Every default is an in-memory stand-in, so previews and
/// tests build without a database.
public struct SettingsServices {
    /// The look of the palette and the other floating windows; the shell applies it.
    public struct AppearanceAccess: Sendable {
        let current: @MainActor @Sendable () -> AppearanceSettings
        let update: @MainActor @Sendable (AppearanceSettings) throws -> Void

        public init(
            current: @escaping @MainActor @Sendable () -> AppearanceSettings = { .standard },
            update: @escaping @MainActor @Sendable (AppearanceSettings) throws -> Void = { _ in }
        ) {
            self.current = current
            self.update = update
        }
    }

    /// Whether the image text recognition runs. Switching it on also starts the backfill.
    public struct ImageTextAccess: Sendable {
        let isEnabled: @Sendable () -> Bool
        let setEnabled: @Sendable (Bool) throws -> Void

        public init(
            isEnabled: @escaping @Sendable () -> Bool = { false },
            setEnabled: @escaping @Sendable (Bool) throws -> Void = { _ in }
        ) {
            self.isEnabled = isEnabled
            self.setEnabled = setEnabled
        }
    }

    /// Whether the scriptable interface is on, and why it could not start when the switch is on.
    public struct ScriptInterfaceAccess: Sendable {
        let isOn: @Sendable () -> Bool
        let setOn: @Sendable (Bool) throws -> Void
        let problem: @Sendable () -> String?

        public init(
            isOn: @escaping @Sendable () -> Bool = { false },
            setOn: @escaping @Sendable (Bool) throws -> Void = { _ in },
            problem: @escaping @Sendable () -> String? = { nil }
        ) {
            self.isOn = isOn
            self.setOn = setOn
            self.problem = problem
        }
    }

    /// Whether the system lets ClipKnot show notifications, and the way to ask for it. The
    /// permission is nil when it cannot be read, as for a build without an app bundle.
    public struct NotificationPermissionAccess: Sendable {
        let current: @Sendable () async -> NotificationPermission?
        let request: @Sendable () async -> Void

        public init(
            current: @escaping @Sendable () async -> NotificationPermission? = { nil },
            request: @escaping @Sendable () async -> Void = {}
        ) {
            self.current = current
            self.request = request
        }
    }

    let copyNotification: CopyNotificationControl
    let notificationPermission: NotificationPermissionAccess
    let capture: CaptureControl
    let limits: CaptureLimits
    let retention: ClipboardRetention
    let paste: PasteControl
    let snippetCapture: SnippetCaptureControl
    let modules: ModuleSwitches
    let queue: PasteQueue
    let imageText: ImageTextAccess
    let scriptInterface: ScriptInterfaceAccess
    let appearance: AppearanceAccess
    let launchAtLogin: LaunchAtLoginController?
    let promoter: SnippetPromoter?
    /// For cleaning stored value remainders.
    let snippets: SnippetStore?
    let secrets: SecretParker?
    let bitwarden: BitwardenSync?
    let installer: any BitwardenInstalling
    let pasteboardAccess: any PasteboardAccessProvider
    let systemContext: SystemContext
    let readsSafariKey: String
    let defaults: UserDefaults
    let onPauseChanged: @MainActor @Sendable () -> Void
    let onShowQueue: @MainActor @Sendable () -> Void
    let onShowPalette: @MainActor @Sendable () -> Void
    let onShowShortcuts: @MainActor @Sendable () -> Void
    let onShowFilterEditor: @MainActor @Sendable () -> Void
    let onImageTextEnabled: @MainActor @Sendable () -> Void

    public init(
        capture: CaptureControl = CaptureControl(),
        limits: CaptureLimits = CaptureLimits(),
        retention: ClipboardRetention = ClipboardRetention(),
        paste: PasteControl = PasteControl(),
        snippetCapture: SnippetCaptureControl = SnippetCaptureControl(),
        modules: ModuleSwitches = ModuleSwitches(),
        queue: PasteQueue = PasteQueue(),
        imageText: ImageTextAccess = ImageTextAccess(),
        scriptInterface: ScriptInterfaceAccess = ScriptInterfaceAccess(),
        copyNotification: CopyNotificationControl = CopyNotificationControl(),
        notificationPermission: NotificationPermissionAccess = NotificationPermissionAccess(),
        appearance: AppearanceAccess = AppearanceAccess(),
        launchAtLogin: LaunchAtLoginController? = nil,
        promoter: SnippetPromoter? = nil,
        snippets: SnippetStore? = nil,
        secrets: SecretParker? = nil,
        bitwarden: BitwardenSync? = nil,
        installer: any BitwardenInstalling = HomebrewBitwardenInstaller(),
        pasteboardAccess: any PasteboardAccessProvider = SystemPasteboardAccessProvider(),
        systemContext: SystemContext = SystemContext(),
        readsSafariKey: String = "readsSafariContext",
        defaults: UserDefaults = .standard,
        onPauseChanged: @escaping @MainActor @Sendable () -> Void = {},
        onShowQueue: @escaping @MainActor @Sendable () -> Void = {},
        onShowPalette: @escaping @MainActor @Sendable () -> Void = {},
        onShowShortcuts: @escaping @MainActor @Sendable () -> Void = {},
        onShowFilterEditor: @escaping @MainActor @Sendable () -> Void = {},
        onImageTextEnabled: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.copyNotification = copyNotification
        self.notificationPermission = notificationPermission
        self.capture = capture
        self.limits = limits
        self.retention = retention
        self.paste = paste
        self.snippetCapture = snippetCapture
        self.modules = modules
        self.queue = queue
        self.imageText = imageText
        self.scriptInterface = scriptInterface
        self.appearance = appearance
        self.launchAtLogin = launchAtLogin
        self.promoter = promoter
        self.snippets = snippets
        self.secrets = secrets
        self.bitwarden = bitwarden
        self.installer = installer
        self.pasteboardAccess = pasteboardAccess
        self.systemContext = systemContext
        self.readsSafariKey = readsSafariKey
        self.defaults = defaults
        self.onPauseChanged = onPauseChanged
        self.onShowQueue = onShowQueue
        self.onShowPalette = onShowPalette
        self.onShowShortcuts = onShowShortcuts
        self.onShowFilterEditor = onShowFilterEditor
        self.onImageTextEnabled = onImageTextEnabled
    }
}
