import SwiftUI

@main
struct EnvManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("Env Manager", id: "main") {
            MainView(model: model)
        }
        .defaultSize(width: 960, height: 620)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Project…") { model.newProject() }
                    .keyboardShortcut("n")
                    .disabled(model.phase != .ready)
                Divider()
                Button("Import from Clipboard") { model.importFromClipboard() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                    .disabled(model.selectedProject == nil)
                Button("Import File…") { model.chooseFileToImport() }
                    .keyboardShortcut("o")
                    .disabled(model.selectedProject == nil)
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.check(userInitiated: true) }
            }
        }

        Settings { SettingsView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // `swift run` starts without a bundle; this gives it a Dock icon and windows anyway.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        UpdateNotifier.setUp()
        Updater.shared.startAutomaticChecks()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
