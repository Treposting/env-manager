import EnvCore
import SwiftUI

/// The test accounts of one environment.
struct LoginListView<Tabs: View>: View {
    @ObservedObject var model: AppModel
    let project: Project
    let environment: String
    @ViewBuilder let tabs: Tabs
    @State private var editing: TestLogin?

    var body: some View {
        let logins = project.logins(in: environment)
        Group {
            if logins.isEmpty {
                EmptyState(symbol: "person.crop.circle", title: "No test logins in \(environment)",
                           message: "Keep the accounts you test with here, each with its username, password and role.") {
                    Button("Add Login…") { add() }
                }
            } else {
                List(logins) { login in
                    LoginRow(login: login, secret: model.workspace.login(login.id)) { editing = login }
                        .contextMenu {
                            Button("Edit…") { editing = login }
                            Button("Delete…", role: .destructive) { delete(login) }
                        }
                }
                .listStyle(.inset)
            }
        }
        .floatingBar {
            tabs
            Spacer(minLength: 0)
            if !logins.isEmpty {
                Button { add() } label: { Label("Add Login", systemImage: "plus") }
                    .glassButtonStyle()
                    .fixedSize()
            }
        }
        .sheet(item: $editing) { LoginEditor(model: model, project: project, login: $0) }
    }

    private func add() { editing = TestLogin(environment: environment, label: "") }

    private func delete(_ login: TestLogin) {
        model.question = DeleteQuestion(
            title: "Delete “\(login.label)”?",
            message: "The login is deleted from this Mac. This can't be undone.",
            button: "Delete Login"
        ) { try $0.deleteLogin(login.id, project: project.id) }
    }
}

private struct LoginRow: View {
    let login: TestLogin
    let secret: LoginSecret?
    let edit: () -> Void
    @State private var isRevealed = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(login.label).fontWeight(.medium)
                if !login.role.isEmpty {
                    Text(login.role).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Text(secret?.username ?? "").lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                CopyButton(label: "Copy username for \(login.label)", text: secret?.username ?? "")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                if let password = secret?.password, !password.isEmpty {
                    SecretText(text: password, isRevealed: isRevealed)
                    RevealButton(name: "password for \(login.label)", isRevealed: $isRevealed)
                    CopyButton(label: "Copy password for \(login.label)", text: password)
                } else {
                    Text("No password").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: edit) { Image(systemName: "pencil").frame(width: 18) }
                .buttonStyle(.borderless)
                .help("Edit \(login.label)")
                .accessibilityLabel("Edit \(login.label)")
        }
        .padding(.vertical, 6)
    }
}

private struct LoginEditor: View {
    @ObservedObject var model: AppModel
    let project: Project
    @State private var login: TestLogin
    @State private var secret: LoginSecret
    @State private var problem: String?
    private let isNew: Bool
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, project: Project, login: TestLogin) {
        self.model = model
        self.project = project
        let saved = model.workspace.login(login.id)
        isNew = saved == nil
        _login = State(initialValue: login)
        _secret = State(initialValue: saved ?? LoginSecret(username: "", password: ""))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Test Login" : "Edit Test Login").font(.headline)
            field("Name") { TextField("Name", text: $login.label, prompt: Text("Shop owner")) }
            field("Role (optional)") { TextField("Role", text: $login.role, prompt: Text("admin")) }
            field("Email or username") {
                TextField("Email or username", text: $secret.username).autocorrectionDisabled()
            }
            field("Password") { SecretField(name: "Password", text: $secret.password) }
            Picker("Environment", selection: $login.environment) {
                ForEach(project.environments, id: \.self) { Text($0).tag($0) }
            }
            .fixedSize()
            SheetButtons(problem: problem, button: "Save",
                         isDisabled: login.label.trimmingCharacters(in: .whitespaces).isEmpty || secret.username.isEmpty,
                         save: save)
        }
        .padding(20)
        .frame(width: 420)
    }

    private func field<Field: View>(_ title: String, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.medium))
            field().labelsHidden().textFieldStyle(.roundedBorder)
        }
    }

    private func save() {
        do {
            try model.change { try $0.saveLogin(login, secret: secret, project: project.id) }
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
