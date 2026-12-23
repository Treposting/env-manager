import AppKit
import EnvCore
import SwiftUI

/// Env values read from the clipboard or a file, waiting for the user to confirm.
struct PendingImport: Identifiable {
    let id = UUID()
    let project: UUID
    let entries: [EnvEntry]
}

/// The app's state: the workspace, what's selected and which sheet is open.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    enum Phase: Equatable {
        case loading, ready
        case failed(String)
    }

    @Published private(set) var phase: Phase = .loading
    @Published var selection: UUID?
    @Published var pendingImport: PendingImport?
    @Published var namePrompt: NamePrompt?
    @Published var question: DeleteQuestion?
    @Published var problem: String?
    let workspace: Workspace
    /// Called after each change made here, so it can be synced.
    var onChange: () -> Void = {}

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Env Manager", isDirectory: true)

    init(workspace: Workspace? = nil) {
        self.workspace = workspace ?? Self.defaultWorkspace()
    }

    private static func defaultWorkspace() -> Workspace {
        #if DEBUG
        if let demo = Demo.workspace() { return demo }
        #endif
        return Workspace(file: folder.appendingPathComponent("projects.json"),
                         secrets: KeychainStorage(service: "io.github.treposting.env-manager"))
    }

    var projects: [Project] { workspace.projects }
    var selectedProject: Project? { selection.flatMap(workspace.project) }

    func load() {
        do {
            try workspace.load()
            phase = .ready
            if selectedProject == nil { selection = projects.first?.id }
            SyncModel.shared.syncNow()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Runs a change and refreshes the windows.
    func change(_ body: (Workspace) throws -> Void) throws {
        objectWillChange.send()
        try body(workspace)
        onChange()
    }

    /// Takes in what another Mac saved, and refreshes the windows.
    func merge(_ version: SyncVersion?, with engine: SyncEngine,
               choices: [SyncConflict: SyncSide]) throws -> SyncEngine.Outcome {
        let outcome = try engine.merge(version, into: workspace, choices: choices)
        if case .conflicts = outcome { return outcome }
        objectWillChange.send()
        if selectedProject == nil { selection = projects.first?.id }
        return outcome
    }

    /// Like `change`, with failures shown in an alert.
    func attempt(_ body: (Workspace) throws -> Void) {
        do { try change(body) } catch { problem = error.localizedDescription }
    }

    // MARK: - Projects and environments

    func newProject() {
        namePrompt = NamePrompt(title: "New Project", button: "Create") { [self] name in
            try change { selection = try $0.addProject(name: name).id }
        }
    }

    func rename(_ project: Project) {
        namePrompt = NamePrompt(title: "Rename Project", button: "Rename", initial: project.name) { [self] name in
            try change { try $0.renameProject(project.id, to: name) }
        }
    }

    func delete(_ project: Project) {
        question = DeleteQuestion(
            title: "Delete “\(project.name)”?",
            message: SyncModel.shared.isOn
                ? "Its keys, values and test logins are deleted from all your synced Macs. This can't be undone."
                : "Its keys, values and test logins are deleted from this Mac. This can't be undone.",
            button: "Delete Project"
        ) { try $0.deleteProject(project.id) }
    }

    // MARK: - Import and export

    func importFromClipboard() {
        startImport(Clipboard.text ?? "", empty: "The clipboard has no env values. Copy lines like KEY=value and try again.")
    }

    func chooseFileToImport() {
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        panel.message = "Choose a .env file"
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importFile(url)
    }

    func importFile(_ url: URL) {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size < 1_000_000, let text = try? String(contentsOf: url, encoding: .utf8) else {
            problem = "“\(url.lastPathComponent)” couldn't be read as a .env file."
            return
        }
        startImport(text, empty: "“\(url.lastPathComponent)” has no lines like KEY=value.")
    }

    func startImport(_ text: String, empty: String = "That text has no lines like KEY=value.") {
        guard phase == .ready, let project = selection else { return }
        let entries = EnvFile.parse(text)
        if entries.isEmpty {
            problem = empty
        } else {
            pendingImport = PendingImport(project: project, entries: entries)
        }
    }

    func saveFile(_ project: Project, environment: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ".env.\(environment)"
        panel.showsHiddenFiles = true
        panel.message = "The file will contain the values in plain text."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(workspace.export(project: project, environment: environment).utf8).write(to: url, options: .atomic)
            // Only this user can read it.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            problem = "The file couldn't be saved. \(error.localizedDescription)"
        }
    }
}
