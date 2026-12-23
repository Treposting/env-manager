import EnvCore
import SwiftUI
import UniformTypeIdentifiers

struct ProjectView: View {
    enum Page { case values, logins }

    @ObservedObject var model: AppModel
    let project: Project
    @State private var chosenEnvironment: String?
    @State private var page = Page.values
    @State private var isDropTarget = false

    /// Falls back to the first one when the chosen environment was renamed or deleted.
    private var environment: String {
        if let chosenEnvironment, project.environments.contains(chosenEnvironment) { return chosenEnvironment }
        return project.environments.first ?? ""
    }

    var body: some View {
        Group {
            switch page {
            case .values:
                KeyListView(model: model, project: project, environment: environment) { environmentTabs }
            case .logins:
                LoginListView(model: model, project: project, environment: environment) { environmentTabs }
            }
        }
        .navigationTitle(project.name)
        .toolbar { toolbar }
        .onDrop(of: [.fileURL, .plainText], isTargeted: $isDropTarget, perform: drop)
        .overlay {
            if isDropTarget {
                Label("Drop to import", systemImage: "square.and.arrow.down")
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 18)
                    .glassSurface(Capsule())
                    .allowsHitTesting(false)
            }
        }
        #if DEBUG
        .onAppear {
            if Demo.screen == "logins" { page = .logins }
            if Demo.screen == "import" { model.startImport(Demo.importText) }
        }
        #endif
    }

    /// One glass capsule holding a tab for each environment. It scrolls when they don't fit.
    private var environmentTabs: some View {
        ViewThatFits(in: .horizontal) {
            tabRow
            ScrollView(.horizontal, showsIndicators: false) { tabRow }
        }
        .clipShape(Capsule())
        .glassSurface(Capsule())
    }

    private var tabRow: some View {
        HStack(spacing: 2) {
            ForEach(project.environments, id: \.self) { name in
                EnvironmentTab(name: name, isSelected: name == environment,
                               missing: page == .values ? missingCount(name) : 0) {
                    chosenEnvironment = name
                }
                .contextMenu { environmentActions(name) }
            }
            Button { addEnvironment() } label: {
                Image(systemName: "plus").frame(width: 28, height: 28).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Add an environment")
            .accessibilityLabel("Add an environment")
        }
        .padding(4)
        .fixedSize()
    }

    /// How many keys have no value there. The tabs show it only next to the values it counts.
    private func missingCount(_ environment: String) -> Int {
        model.workspace.missingKeys(project: project, environment: environment).count
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("Show", selection: $page) {
                Text("Values").tag(Page.values)
                Text("Test Logins").tag(Page.logins)
            }
            .pickerStyle(.segmented)
        }
        ToolbarItemGroup {
            Button { model.importFromClipboard() } label: { Label("Paste .env", systemImage: "doc.on.clipboard") }
                .help("Import env values from the clipboard (⇧⌘V)")
            Menu {
                Button("Copy as .env") {
                    Clipboard.copySecret(model.workspace.export(project: project, environment: environment))
                }
                Button("Save as File…") { model.saveFile(project, environment: environment) }
            } label: {
                Label("Export \(environment)", systemImage: "square.and.arrow.up")
            }
            .disabled(project.keys.isEmpty)
            .help("Export \(environment)")
            Menu {
                Button("Import File…") { model.chooseFileToImport() }
                Divider()
                Button("Add Environment…") { addEnvironment() }
                environmentActions(environment)
                Divider()
                Button("Rename Project…") { model.rename(project) }
                Button("Delete Project…", role: .destructive) { model.delete(project) }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
        }
    }

    @ViewBuilder
    private func environmentActions(_ name: String) -> some View {
        Button("Rename “\(name)”…") {
            model.namePrompt = NamePrompt(title: "Rename Environment", button: "Rename", initial: name) { new in
                try model.change { try $0.renameEnvironment(name, to: new, project: project.id) }
                if name == environment { chosenEnvironment = new.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
        }
        Button("Delete “\(name)”…", role: .destructive) {
            model.question = DeleteQuestion(
                title: "Delete “\(name)”?",
                message: "Its values and test logins are deleted. The keys stay in the other environments. This can't be undone.",
                button: "Delete Environment"
            ) { try $0.deleteEnvironment(name, project: project.id) }
        }
        .disabled(project.environments.count == 1)
    }

    private func addEnvironment() {
        model.namePrompt = NamePrompt(title: "New Environment", button: "Add") { name in
            try model.change { try $0.addEnvironment(name, project: project.id) }
            chosenEnvironment = name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in AppModel.shared.importFile(url) }
            }
        } else {
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text else { return }
                Task { @MainActor in AppModel.shared.startImport(text) }
            }
        }
        return true
    }
}

private struct EnvironmentTab: View {
    let name: String
    let isSelected: Bool
    let missing: Int
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 6) {
                Text(name).fontWeight(isSelected ? .semibold : .regular)
                if missing > 0 {
                    Text("\(missing)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .background(Color.orange.opacity(0.25), in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(isSelected ? Color.accentColor.opacity(0.18) : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(missing == 0 ? name : "\(name): \(missing) without a value")
        .accessibilityLabel(missing == 0 ? name : "\(name), \(missing) without a value")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
