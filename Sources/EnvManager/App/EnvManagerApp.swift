import SwiftUI

@main
struct EnvManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("Env Manager", id: "main") {
            #if DEBUG
            if Demo.screen == "sync" || Demo.screen == "password" {
                SettingsView(model: model).task { model.load() }
            } else {
                MainView(model: model)
            }
            #else
            MainView(model: model)
            #endif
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
                SyncCommand()
            }
        }

        Settings { SettingsView(model: model) }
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
        SyncModel.shared.start()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        SyncModel.shared.finishBeforeQuitting { sender.reply(toApplicationShouldTerminate: true) } ? .terminateLater : .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
