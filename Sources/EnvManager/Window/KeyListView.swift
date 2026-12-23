import EnvCore
import SwiftUI

/// The keys of a project with their values in one environment.
struct KeyListView: View {
    @ObservedObject var model: AppModel
    let project: Project
    let environment: String
    @State private var search = ""
    @State private var onlyMissing = false
    @State private var editor: KeyEditor.Target?

    var body: some View {
        let values = model.workspace.values(project: project.id, environment: environment)
        let missing = project.missingKeys(in: values)
        VStack(spacing: 0) {
            if project.keys.isEmpty {
                EmptyState(symbol: "key", title: "No keys yet",
                           message: "Copy a .env file's contents and paste them here, or drop the file on this window.") {
                    Button("Add Key…") { editor = .new }
                    Button("Paste .env") { model.importFromClipboard() }
                }
            } else {
                bar(missing: missing.count)
                list(values: values, missing: missing)
            }
        }
        .sheet(item: $editor) { KeyEditor(model: model, project: project, target: $0) }
        .onChange(of: environment) { _ in onlyMissing = false }
        #if DEBUG
        .onAppear { if Demo.screen == "key" { editor = .existing("PAYMENT_KEY") } }
        #endif
    }

    private func bar(missing: Int) -> some View {
        HStack(spacing: 12) {
            TextField("Search keys", text: $search)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 240)
            if missing > 0 || onlyMissing {
                Toggle(isOn: $onlyMissing) {
                    Label("\(missing) without a value", systemImage: "exclamationmark.triangle.fill")
                }
                .toggleStyle(.button)
                .tint(.orange)
                .help("Show only keys without a value in \(environment)")
            }
            Spacer()
            Button { editor = .new } label: { Label("Add Key", systemImage: "plus") }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func list(values: [String: String], missing: [String]) -> some View {
        let shown = (onlyMissing ? missing : project.keys).filter {
            search.isEmpty || $0.localizedCaseInsensitiveContains(search)
        }
        return List(shown, id: \.self) { key in
            KeyRow(key: key, value: values[key] ?? "", missingElsewhere: missingElsewhere(key)) {
                editor = .existing(key)
            }
            .contextMenu {
                Button("Edit…") { editor = .existing(key) }
                Button("Delete…", role: .destructive) { delete(key) }
            }
        }
        .listStyle(.inset)
        // A new list for each environment, so shown values are hidden again after switching.
        .id(environment)
        .overlay {
            if shown.isEmpty {
                Text(search.isEmpty ? "Every key has a value." : "No keys match “\(search)”.")
                    .foregroundStyle(.secondary)
            }
        }
        .onPasteCommand(of: [.plainText]) { _ in model.importFromClipboard() }
    }

    private func missingElsewhere(_ key: String) -> [String] {
        project.environments.filter {
            $0 != environment && (model.workspace.values(project: project.id, environment: $0)[key] ?? "").isEmpty
        }
    }

    private func delete(_ key: String) {
        model.question = DeleteQuestion(
            title: "Delete \(key)?",
            message: "The key and its values are deleted from every environment. This can't be undone.",
            button: "Delete Key"
        ) { try $0.deleteKey(key, project: project.id) }
    }
}

private struct KeyRow: View {
    let key: String
    let value: String
    let missingElsewhere: [String]
    let edit: () -> Void
    @State private var isRevealed = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(key)
                    .font(.system(.body, design: .monospaced).weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !missingElsewhere.isEmpty {
                    Text("No value in \(missingElsewhere.formatted(.list(type: .and)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if value.isEmpty {
                    Button(action: edit) {
                        Label("Add a value", systemImage: "exclamationmark.triangle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.orange)
                } else {
                    SecretText(text: value, isRevealed: isRevealed)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Kept in place when there's no value, so the columns line up.
            HStack(spacing: 12) {
                RevealButton(name: key, isRevealed: $isRevealed)
                CopyButton(label: "Copy \(key)", text: value)
            }
            .opacity(value.isEmpty ? 0 : 1)
            .disabled(value.isEmpty)
            .accessibilityHidden(value.isEmpty)
            Button(action: edit) { Image(systemName: "pencil").frame(width: 18) }
                .buttonStyle(.borderless)
                .help("Edit \(key)")
                .accessibilityLabel("Edit \(key)")
        }
        .padding(.vertical, 6)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }
}

/// Adds or changes a key, with its value in every environment side by side.
struct KeyEditor: View {
    enum Target: Identifiable {
        case new
        case existing(String)

        var key: String? { if case .existing(let key) = self { return key } else { return nil } }
        var id: String { key ?? "" }
    }

    @ObservedObject var model: AppModel
    let project: Project
    let target: Target
    @State private var name: String
    @State private var values: [String: String]
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, project: Project, target: Target) {
        self.model = model
        self.project = project
        self.target = target
        _name = State(initialValue: target.key ?? "")
        var values: [String: String] = [:]
        if let key = target.key {
            for environment in project.environments {
                values[environment] = model.workspace.values(project: project.id, environment: environment)[key]
            }
        }
        _values = State(initialValue: values)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(target.key == nil ? "New Key" : "Edit Key").font(.headline)
            TextField("Key, such as API_URL", text: $name)
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(project.environments, id: \.self) { environment in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(environment).font(.subheadline.weight(.medium))
                            SecretField(name: "Value in \(environment)", text: value(in: environment))
                        }
                    }
                }
                .padding(2)
            }
            .frame(maxHeight: 340)
            .fixedSize(horizontal: false, vertical: true)
            SheetButtons(problem: problem, button: "Save", isDisabled: name.isEmpty, save: save)
        }
        .padding(20)
        .frame(width: 480)
    }

    private func value(in environment: String) -> Binding<String> {
        Binding(get: { values[environment] ?? "" }, set: { values[environment] = $0 })
    }

    private func save() {
        do {
            try model.change { try $0.saveKey(name, renaming: target.key, values: values, project: project.id) }
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
