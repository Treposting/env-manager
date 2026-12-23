import Foundation

/// App settings. Never holds anything from a project.
enum Preferences {
    static let autoCheckKey = "autoCheckUpdates"
    static let notifyKey = "notifyUpdates"

    static var autoCheckUpdates: Bool { bool(autoCheckKey) }
    static var notifyUpdates: Bool { bool(notifyKey) }

    static var skippedVersion: String? {
        get { UserDefaults.standard.string(forKey: "skippedVersion") }
        set { UserDefaults.standard.set(newValue, forKey: "skippedVersion") }
    }

    /// Both settings are on until turned off.
    private static func bool(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
