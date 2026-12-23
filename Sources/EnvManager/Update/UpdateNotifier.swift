import AppKit
import UserNotifications

/// Tells the user about a new version found in the background: one macOS notification per
/// version (if they allow notifications). Clicking it opens the update window.
@MainActor
enum UpdateNotifier {
    private static let delegate = Delegate()
    private static let notifiedKey = "notifiedUpdateVersion"

    /// macOS notifications crash a program that isn't in an app bundle, such as `swift run`.
    private static var isBundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    /// Call once at launch so clicks on Env Manager's notifications reach it.
    static func setUp() {
        guard isBundled else { return }
        UNUserNotificationCenter.current().delegate = delegate
    }

    static func announce(version: String, headline: String? = nil) {
        guard isBundled, Preferences.notifyUpdates,
              UserDefaults.standard.string(forKey: notifiedKey) != version else { return }
        UserDefaults.standard.set(version, forKey: notifiedKey)
        Task {
            let center = UNUserNotificationCenter.current()
            // macOS asks the first time; after that the user's choice in System Settings applies.
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "Env Manager \(version) is available"
            content.body = headline.map { "New: \($0). Click to see what's new and install it." }
                ?? "Click to see what's new and install it."
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: "env-manager.update", content: content, trigger: nil))
        }
    }

    private final class Delegate: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(_ center: UNUserNotificationCenter,
                                    didReceive response: UNNotificationResponse) async {
            await MainActor.run { Updater.shared.showWindow() }
        }

        /// Shows the banner even while Env Manager's own window is in front.
        func userNotificationCenter(_ center: UNUserNotificationCenter,
                                    willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
            [.banner, .sound]
        }
    }
}
