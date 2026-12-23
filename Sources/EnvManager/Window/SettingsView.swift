import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @AppStorage(Preferences.autoCheckKey) private var autoCheck = true
    @AppStorage(Preferences.notifyKey) private var notify = true
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Form {
            SyncSection(model: model)
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $autoCheck)
                Toggle("Notify me when an update is available", isOn: $notify)
                    .disabled(!autoCheck)
                LabeledContent("Version \(updater.currentVersion)") {
                    Button(updater.isReadyToInstall ? "Restart to Update" : "Check Now") {
                        if updater.isReadyToInstall {
                            updater.restartToUpdate()
                        } else {
                            updater.check(userInitiated: true)
                        }
                    }
                }
                Text("Env Manager asks GitHub for a new version every hour while it's open. It sends nothing about your projects.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
