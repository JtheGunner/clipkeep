import ClipKnotCore
import ClipKnotUI
@preconcurrency import UserNotifications
import os

/// Shows silent notifications in the Notification Center and reads the permission for them.
/// `SecretNotifier` is the center's delegate, so they also appear while ClipKnot is in front.
struct SystemNotificationDelivery: NotificationDelivery {
    private static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "notifications")

    /// Notifications need an app bundle; a bare executable (swift run) has none.
    private static var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    func deliver(identifier: String, title: String, body: String) {
        guard let center = Self.center else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil)) {
            error in
            // Without the permission this fails; the copy itself is already done.
            if let error {
                Self.logger.error(
                    "Notification failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    func remove(identifier: String) {
        Self.center?.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    static func permission() async -> NotificationPermission? {
        guard let center else { return nil }
        return await withCheckedContinuation { continuation in
            center.getNotificationSettings { settings in
                switch settings.authorizationStatus {
                case .notDetermined: continuation.resume(returning: .notAsked)
                case .denied: continuation.resume(returning: .denied)
                default: continuation.resume(returning: .allowed)
                }
            }
        }
    }

    static func requestPermission() async {
        guard let center else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            center.requestAuthorization(options: [.alert]) { _, error in
                if let error {
                    Self.logger.error(
                        "Notification permission failed: \(String(describing: error), privacy: .public)"
                    )
                }
                continuation.resume()
            }
        }
    }
}
