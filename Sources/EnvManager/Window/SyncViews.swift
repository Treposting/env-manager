import AppKit
import EnvCore
import SwiftUI

/// "Sync Now" in the app menu, while sync is on.
struct SyncCommand: View {
    @ObservedObject private var sync = SyncModel.shared

    var body: some View {
        if sync.isOn { Button("Sync Now") { sync.syncNow() } }
    }
}

/// Sync in Settings: setting it up, how it's going, and turning it off.
struct SyncSection: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var sync = SyncModel.shared
    @State private var setup: SyncSetup?
    @State private var isTurningOff = false

    var body: some View {
        Section("Sync") {
            if let folder = sync.folder {
                LabeledContent("Folder") {
                    Button(FileManager.default.displayName(atPath: folder.path)) {
                        NSWorkspace.shared.activateFileViewerSelecting([folder.appendingPathComponent(SyncFile.name)])
                    }
                    .help("Show in Finder")
                }
                LabeledContent { action(folder) } label: { status }
                Button("Turn Off Sync…") { isTurningOff = true }
            } else {
                LabeledContent("Keep your Macs in step") {
                    Button("Set Up…", action: chooseFolder).disabled(model.phase != .ready)
                }
                Text("Choose a folder in iCloud Drive, Dropbox or similar. Everything is saved there in one file, encrypted with a password only you know.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(item: $setup) { SyncPasswordSheet(setup: $0) }
        .alert("Turn off sync?", isPresented: $isTurningOff) {
            Button("Turn Off") { sync.turnOff() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your projects stay on this Mac. The encrypted file stays in its folder for your other Macs.")
        }
        #if DEBUG
        .onAppear {
            if Demo.screen == "password" { setup = SyncSetup(folder: URL(fileURLWithPath: "/tmp/iCloud Drive"), hasFile: false) }
        }
        #endif
    }

    @ViewBuilder
    private var status: some View {
        if !sync.conflicts.isEmpty {
            WarningLabel(text: "Waiting for you to choose between changes, in the main window")
        } else {
            switch sync.status {
            case .waiting: Text("Waiting")
            case .syncing: Text("Syncing…")
            case .synced(let date): Text("Synced at \(date.formatted(date: .omitted, time: .shortened))")
            case .needsPassword: WarningLabel(text: "The sync file has another password now")
            case .failed(let message): WarningLabel(text: message)
            }
        }
    }

    @ViewBuilder
    private func action(_ folder: URL) -> some View {
        if sync.status == .needsPassword {
            Button("Enter Password…") { setup = SyncSetup(folder: folder, hasFile: true) }
        } else {
            Button("Sync Now") { sync.syncNow() }.disabled(sync.status == .syncing)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = "Choose a folder that iCloud Drive, Dropbox or another service keeps on all your Macs"
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        setup = SyncSetup(folder: folder, hasFile: SyncEngine.hasFile(in: folder))
    }
}

struct SyncSetup: Identifiable {
    let id = UUID()
    let folder: URL
    /// Another Mac already made the file, so its password is needed instead of a new one.
    let hasFile: Bool
}

private struct SyncPasswordSheet: View {
    let setup: SyncSetup
    @State private var password = ""
    @State private var repeated = ""
    @State private var problem: String?
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(setup.hasFile ? "Enter the Sync Password" : "Choose a Sync Password").font(.headline)
            Text(setup.hasFile
                 ? "“\(folderName)” already has a sync file. Enter the password you chose on your other Mac."
                 : "Anyone with this password and the file can read your values, so use one you don't use anywhere else. If you forget it, the file can't be opened. Keep it in your password manager.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
            if !setup.hasFile {
                SecureField("Repeat the password", text: $repeated)
                    .textFieldStyle(.roundedBorder)
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
            SheetButtons(problem: problem, button: isWorking ? "Turning On…" : "Turn On Sync",
                         isDisabled: isWorking || !isReady, save: turnOn)
        }
        .disabled(isWorking)
        .padding(20)
        .frame(width: 400)
    }

    private var folderName: String { FileManager.default.displayName(atPath: setup.folder.path) }

    private var isReady: Bool {
        setup.hasFile ? !password.isEmpty : password.count >= SyncFile.minimumPassword && password == repeated
    }

    private var hint: String {
        if password.count < SyncFile.minimumPassword { return "Use at least \(SyncFile.minimumPassword) characters." }
        if !repeated.isEmpty, password != repeated { return "The passwords don't match." }
        return "Already syncing another Mac? Cancel, and wait until “\(SyncFile.name)” appears in the folder."
    }

    private func turnOn() {
        isWorking = true
        problem = nil
        Task {
            do {
                try await SyncModel.shared.turnOn(folder: setup.folder, password: password)
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
            isWorking = false
        }
    }
}

/// Lets the user pick a side for everything that was changed differently on two Macs.
struct ConflictSheet: View {
    // Kept as they were when the sheet opened, so a choice always belongs to what was shown.
    @State private var conflicts = SyncModel.shared.conflicts
    @State private var choices: [SyncConflict: SyncSide] = [:]
    @State private var showsValues = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose Which Changes to Keep").font(.headline)
            Text("These were changed on this Mac and on another one. Syncing continues when you've chosen.")
                .foregroundStyle(.secondary)
            List(conflicts) { conflict in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(conflict.title)
                            Text(conflict.project).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker(conflict.title, selection: $choices[conflict]) {
                            Text("This Mac").tag(SyncSide?.some(.mine))
                            Text("Other Mac").tag(SyncSide?.some(.theirs))
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                    if showsValues {
                        value("This Mac", conflict.mine)
                        value("Other Mac", conflict.theirs)
                    }
                }
                .padding(.vertical, 5)
            }
            .listStyle(.inset)
            .frame(height: 280)
            .clipShape(Surface.tile)
            .overlay(Surface.tile.strokeBorder(Color.primary.opacity(0.08)))
            Toggle("Show values", isOn: $showsValues)
            SheetButtons(button: "Keep These", isDisabled: choices.count < conflicts.count) {
                SyncModel.shared.resolve(choices)
                dismiss()
            }
        }
        .padding(20)
        .frame(width: 580)
        #if DEBUG
        .onAppear { if Demo.screen == "conflicts" { showsValues = true } }
        #endif
    }

    private func value(_ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
            // In full: a shortened value could hide the part that differs.
            Text(text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
        }
        .font(.caption)
    }
}
