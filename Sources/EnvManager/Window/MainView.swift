import EnvCore
import SwiftUI

struct MainView: View {
    @ObservedObject var model: AppModel
    @State private var isResolving = false

    var body: some View {
        content
            .frame(minWidth: 760, minHeight: 460)
            // After the window is up, so a Keychain prompt appears over it.
            .task { if model.phase == .loading { model.load() } }
            .sheet(item: $model.namePrompt) { NamePromptView(prompt: $0) }
            .sheet(isPresented: $isResolving) { ConflictSheet() }
            #if DEBUG
            .onAppear { if Demo.screen == "conflicts" { isResolving = true } }
            #endif
            .sheet(item: $model.pendingImport) { ImportSheet(model: model, pending: $0) }
            .alert("Something went wrong", isPresented: isPresent($model.problem)) {
                Button("OK") {}
            } message: {
                Text(model.problem ?? "")
            }
            .alert(model.question?.title ?? "", isPresented: isPresent($model.question), presenting: model.question) { question in
                Button(question.button, role: .destructive) { model.attempt(question.delete) }
                Button("Cancel", role: .cancel) {}
            } message: { question in
                Text(question.message)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            EmptyState(symbol: "lock", title: "Your projects couldn't be opened", message: message) {
                Button("Show Data Folder") { NSWorkspace.shared.open(AppModel.folder) }
                Button("Try Again") { model.load() }.keyboardShortcut(.defaultAction)
            }
        case .ready:
            NavigationSplitView {
                Sidebar(model: model) { isResolving = true }
                    .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 320)
            } detail: {
                if let project = model.selectedProject {
                    ProjectView(model: model, project: project).id(project.id)
                } else {
                    EmptyState(symbol: "square.stack.3d.up", title: model.projects.isEmpty ? "No projects yet" : "No project selected",
                               message: "A project keeps its env values and test logins together, for each environment.") {
                        Button("New Project…") { model.newProject() }
                    }
                }
            }
        }
    }

    private func isPresent<T>(_ item: Binding<T?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}

private struct Sidebar: View {
    @ObservedObject var model: AppModel
    let resolveConflicts: () -> Void
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var sync = SyncModel.shared

    var body: some View {
        List(selection: $model.selection) {
            Section("Projects") {
                ForEach(model.projects) { project in
                    Label(project.name, systemImage: "shippingbox")
                        .badge(missing(in: project))
                        .contextMenu {
                            Button("Rename…") { model.rename(project) }
                            Button("Delete…", role: .destructive) { model.delete(project) }
                        }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                if updater.hasUpdate, let version = updater.latestVersion {
                    Button { updater.showWindow() } label: {
                        Label(updater.isReadyToInstall ? "Restart to update" : "Update to \(version.description)",
                              systemImage: "arrow.down.circle.fill")
                    }
                    .glassButtonStyle(prominent: true)
                }
                if !sync.conflicts.isEmpty {
                    Button(action: resolveConflicts) {
                        WarningLabel(text: sync.conflicts.count == 1 ? "1 change to choose" : "\(sync.conflicts.count) changes to choose")
                    }
                    .glassButtonStyle()
                } else if let problem = sync.problem {
                    Button { model.problem = problem } label: { WarningLabel(text: "Not syncing") }
                        .glassButtonStyle()
                }
                Button { model.newProject() } label: { Label("New Project", systemImage: "plus") }
                    .glassButtonStyle()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "3 missing" next to a project, or nothing when every key has a value.
    private func missing(in project: Project) -> Text? {
        let count = project.environments.reduce(0) {
            $0 + model.workspace.missingKeys(project: project, environment: $1).count
        }
        return count == 0 ? nil : Text("\(count) missing")
    }
}
