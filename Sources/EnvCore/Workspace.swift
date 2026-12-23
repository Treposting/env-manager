import Foundation

public enum WorkspaceError: LocalizedError, Equatable {
    case notLoaded
    case damagedProjects
    case damagedVault
    case invalidKey
    case emptyName
    case nameTaken(String)
    case lastEnvironment
    case notFound

    public var errorDescription: String? {
        switch self {
        case .notLoaded: return "Your projects haven't loaded yet."
        case .damagedProjects: return "The project list couldn't be read. Nothing was changed."
        case .damagedVault: return "The values saved in the Keychain couldn't be read. Nothing was changed."
        case .invalidKey:
            return "Use letters, numbers, underscores and dots for a key, and don't start with a number."
        case .emptyName: return "Enter a name."
        case .nameTaken(let name): return "“\(name)” already exists."
        case .lastEnvironment: return "A project needs at least one environment."
        case .notFound: return "That item no longer exists."
        }
    }
}

/// All projects and their secrets. Each change saves the names to a JSON file and the values to
/// secret storage; if either save fails, nothing changes.
public final class Workspace {
    public private(set) var projects: [Project] = []
    private var vault = VaultContents()
    private var isLoaded = false
    private let file: URL
    private let secrets: SecretStorage

    public init(file: URL, secrets: SecretStorage) {
        self.file = file
        self.secrets = secrets
    }

    public func load() throws {
        var loaded: [Project] = []
        if FileManager.default.fileExists(atPath: file.path) {
            let data = try Data(contentsOf: file)
            guard let decoded = try? JSONDecoder().decode([Project].self, from: data) else {
                throw WorkspaceError.damagedProjects
            }
            loaded = decoded
        }
        var contents = VaultContents()
        if let data = try secrets.read() {
            // The decoding error can quote what it was reading, so it isn't passed on.
            guard let decoded = try? JSONDecoder().decode(VaultContents.self, from: data) else {
                throw WorkspaceError.damagedVault
            }
            contents = decoded
        }
        projects = loaded
        vault = contents
        isLoaded = true
    }

    // MARK: - Reading

    public func project(_ id: UUID) -> Project? { projects.first { $0.id == id } }

    public func values(project: UUID, environment: String) -> [String: String] {
        vault.values(project: project, environment: environment)
    }

    public func missingKeys(project: Project, environment: String) -> [String] {
        project.missingKeys(in: values(project: project.id, environment: environment))
    }

    /// The environment as `.env` text, in the project's key order. Missing keys are left empty.
    public func export(project: Project, environment: String) -> String {
        let values = values(project: project.id, environment: environment)
        return EnvFile.export(project.keys.map { EnvEntry(key: $0, value: values[$0] ?? "") })
    }

    public func login(_ id: UUID) -> LoginSecret? { vault.login(id) }

    // MARK: - Projects

    @discardableResult
    public func addProject(name: String) throws -> Project {
        let project = Project(name: try freeName(name, among: projects.map(\.name)))
        try commit { projects, _ in projects.append(project) }
        return project
    }

    public func renameProject(_ id: UUID, to name: String) throws {
        let name = try freeName(name, among: projects.filter { $0.id != id }.map(\.name))
        try change(id) { project, _ in project.name = name }
    }

    public func deleteProject(_ id: UUID) throws {
        guard let project = project(id) else { throw WorkspaceError.notFound }
        try commit { projects, vault in
            projects.removeAll { $0.id == id }
            vault.removeProject(id)
            project.logins.forEach { vault.setLogin(nil, id: $0.id) }
        }
    }

    // MARK: - Environments

    public func addEnvironment(_ name: String, project id: UUID) throws {
        let name = try freeName(name, among: project(id)?.environments ?? [])
        try change(id) { project, _ in project.environments.append(name) }
    }

    public func renameEnvironment(_ old: String, to new: String, project id: UUID) throws {
        let new = try freeName(new, among: (project(id)?.environments ?? []).filter { $0 != old })
        guard new != old else { return }
        try change(id) { project, vault in
            guard let index = project.environments.firstIndex(of: old) else { throw WorkspaceError.notFound }
            project.environments[index] = new
            for index in project.logins.indices where project.logins[index].environment == old {
                project.logins[index].environment = new
            }
            vault.renameEnvironment(old, to: new, project: id)
        }
    }

    public func deleteEnvironment(_ name: String, project id: UUID) throws {
        try change(id) { project, vault in
            guard project.environments.contains(name) else { throw WorkspaceError.notFound }
            guard project.environments.count > 1 else { throw WorkspaceError.lastEnvironment }
            project.environments.removeAll { $0 == name }
            project.logins(in: name).forEach { vault.setLogin(nil, id: $0.id) }
            project.logins.removeAll { $0.environment == name }
            vault.removeEnvironment(name, project: id)
        }
    }

    // MARK: - Keys

    /// Adds a key, or changes one (`renaming`), with its values by environment. Environments
    /// that aren't in `values` keep what they have.
    public func saveKey(_ name: String, renaming old: String? = nil, values: [String: String],
                        project id: UUID) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard EnvFile.isValidKey(name) else { throw WorkspaceError.invalidKey }
        try change(id) { project, vault in
            if name != old, project.keys.contains(name) { throw WorkspaceError.nameTaken(name) }
            if let old {
                guard let index = project.keys.firstIndex(of: old) else { throw WorkspaceError.notFound }
                project.keys[index] = name
                if name != old { vault.renameKey(old, to: name, project: id) }
            } else {
                project.addKeys([name])
            }
            for (environment, value) in values where project.environments.contains(environment) {
                vault.setValue(value, project: id, environment: environment, key: name)
            }
        }
    }

    /// Removes a key and its values from every environment.
    public func deleteKey(_ key: String, project id: UUID) throws {
        try change(id) { project, vault in
            project.keys.removeAll { $0 == key }
            vault.removeKey(key, project: id)
        }
    }

    public func plan(_ entries: [EnvEntry], project: Project, environment: String) -> ImportPlan {
        ImportPlan(entries: entries, existing: values(project: project.id, environment: environment),
                   keys: project.keys)
    }

    /// Saves imported entries. One without a value adds its key but never clears a saved value.
    public func importEntries(_ entries: [EnvEntry], project id: UUID, environment: String) throws {
        try change(id) { project, vault in
            guard project.environments.contains(environment) else { throw WorkspaceError.notFound }
            project.addKeys(entries.map(\.key))
            for entry in entries where !entry.value.isEmpty {
                vault.setValue(entry.value, project: id, environment: environment, key: entry.key)
            }
        }
    }

    // MARK: - Test logins

    /// Adds a login, or replaces the one with the same id.
    public func saveLogin(_ login: TestLogin, secret: LoginSecret, project id: UUID) throws {
        try change(id) { project, vault in
            guard project.environments.contains(login.environment) else { throw WorkspaceError.notFound }
            if let index = project.logins.firstIndex(where: { $0.id == login.id }) {
                project.logins[index] = login
            } else {
                project.logins.append(login)
            }
            vault.setLogin(secret, id: login.id)
        }
    }

    public func deleteLogin(_ login: UUID, project id: UUID) throws {
        try change(id) { project, vault in
            project.logins.removeAll { $0.id == login }
            vault.setLogin(nil, id: login)
        }
    }

    // MARK: - Sync

    /// The key to the sync file, or nil when sync is off.
    public var syncKey: SyncKey? { vault.syncKey }

    public func setSyncKey(_ key: SyncKey?) throws {
        try commit { _, vault in vault.syncKey = key }
    }

    var snapshot: SyncSnapshot { SyncSnapshot(projects: projects, vault: vault) }

    /// Takes over the result of a merge.
    func replace(with snapshot: SyncSnapshot) throws {
        try commit { projects, vault in
            let key = vault.syncKey
            projects = snapshot.projects
            vault = snapshot.vault
            vault.syncKey = key
        }
    }

    // MARK: - Saving

    private func change(_ id: UUID, _ body: (inout Project, inout VaultContents) throws -> Void) throws {
        try commit { projects, vault in
            guard let index = projects.firstIndex(where: { $0.id == id }) else { throw WorkspaceError.notFound }
            try body(&projects[index], &vault)
        }
    }

    private func commit(_ body: (inout [Project], inout VaultContents) throws -> Void) throws {
        guard isLoaded else { throw WorkspaceError.notLoaded }
        var newProjects = projects
        var newVault = vault
        try body(&newProjects, &newVault)

        let vaultChanged = newVault != vault
        if vaultChanged { try secrets.write(JSONEncoder().encode(newVault)) }
        if newProjects != projects {
            do {
                try save(newProjects)
            } catch {
                if vaultChanged { try? secrets.write(JSONEncoder().encode(vault)) }
                throw error
            }
        }
        projects = newProjects
        vault = newVault
    }

    private func save(_ projects: [Project]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(projects).write(to: file, options: .atomic)
    }

    /// The trimmed name, if it isn't empty or already used (ignoring case).
    private func freeName(_ name: String, among names: [String]) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw WorkspaceError.emptyName }
        if let taken = names.first(where: { $0.lowercased() == name.lowercased() }) {
            throw WorkspaceError.nameTaken(taken)
        }
        return name
    }
}
