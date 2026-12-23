import Foundation

/// Everything that syncs: the projects and their secrets.
struct SyncSnapshot: Codable, Equatable {
    let projects: [Project]
    let vault: VaultContents

    init(projects: [Project] = [], vault: VaultContents = VaultContents()) {
        self.init(projects.map { ProjectState($0, vault: vault) })
    }

    /// Built from the projects' own values, so leftovers in the vault and the sync key stay out.
    fileprivate init(_ states: [ProjectState]) {
        var vault = VaultContents()
        for state in states {
            let id = state.project.id
            for (environment, values) in state.values {
                for (key, value) in values { vault.setValue(value, project: id, environment: environment, key: key) }
            }
            for (login, secret) in state.secrets { vault.setLogin(secret, id: login) }
        }
        projects = states.map(\.project)
        self.vault = vault
    }

    fileprivate var states: [ProjectState] { projects.map { ProjectState($0, vault: vault) } }
}

public enum SyncSide { case mine, theirs }

/// Something both Macs changed in different ways, for the user to decide.
public struct SyncConflict: Identifiable, Hashable {
    public let id: String
    public let project: String
    /// What it is, such as "API_KEY in staging".
    public let title: String
    /// Can hold secrets, so hide them until the user asks.
    public let mine: String
    public let theirs: String

    public init(id: String, project: String, title: String, mine: String, theirs: String) {
        self.id = id
        self.project = project
        self.title = title
        self.mine = mine
        self.theirs = theirs
    }
}

/// Combines this Mac's projects with another Mac's, starting from the last version both had.
/// A change made on one side is taken. When one side deleted what the other changed, the change
/// is kept. When both changed the same thing, it becomes a conflict.
struct SyncMerge {
    private(set) var result = SyncSnapshot()
    /// While there are any, `result` isn't complete and must not be saved.
    private(set) var conflicts: [SyncConflict] = []
    private let choices: [SyncConflict: SyncSide]

    init(base: SyncSnapshot, mine: SyncSnapshot, theirs: SyncSnapshot, choices: [SyncConflict: SyncSide] = [:]) {
        self.choices = choices
        let base = base.states
        var mine = mine.states
        var theirs = theirs.states
        for old in base {
            let here = mine.first { $0.id == old.id }
            let there = theirs.first { $0.id == old.id }
            if here == nil, let there, there != old { mine.append(old) }
            if there == nil, let here, here != old { theirs.append(old) }
        }
        var merged: [ProjectState] = []
        for id in Self.list(base: base.map(\.id), mine: mine.map(\.id), theirs: theirs.map(\.id)) {
            let here = mine.first { $0.id == id }
            let there = theirs.first { $0.id == id }
            if let here, let there {
                merged.append(project(base: base.first { $0.id == id }, mine: here, theirs: there))
            } else if let only = here ?? there {
                merged.append(only)
            }
        }
        // The same project made by hand on two Macs is two projects. Keep both, with names to tell them apart.
        var names = Set<String>()
        for index in merged.indices {
            let name = merged[index].project.name
            var number = 2
            while !names.insert(merged[index].project.name.lowercased()).inserted {
                merged[index].project.name = "\(name) \(number)"
                number += 1
            }
        }
        result = SyncSnapshot(merged)
    }

    private mutating func project(base: ProjectState?, mine: ProjectState, theirs: ProjectState) -> ProjectState {
        var mine = mine
        var theirs = theirs
        if let base {
            mine.restore(changedIn: theirs, since: base)
            theirs.restore(changedIn: mine, since: base)
        }
        let id = mine.id.uuidString
        let shown = mine.project.name
        var result = mine
        result.project.name = pick("\(id)/name", project: shown, title: "Project name", base: base?.project.name,
                                   mine: mine.project.name, theirs: theirs.project.name) { $0 } ?? shown

        var environments = Self.list(base: base?.project.environments ?? [], mine: mine.project.environments,
                                     theirs: theirs.project.environments)
        if environments.isEmpty {
            // Each side deleted what the other kept, but a project needs an environment.
            if let base { mine.project.environments.forEach { theirs.restore(environment: $0, from: base) } }
            environments = mine.project.environments
        }
        let keys = Self.list(base: base?.project.keys ?? [], mine: mine.project.keys, theirs: theirs.project.keys)
        result.project.environments = environments
        result.project.keys = keys
        result.values = [:]
        for environment in environments {
            for key in keys {
                result.values[environment, default: [:]][key] = pick(
                    "\(id)/value/\(environment)/\(key)", project: shown, title: "\(key) in \(environment)",
                    base: base?.values[environment]?[key], mine: mine.values[environment]?[key],
                    theirs: theirs.values[environment]?[key]
                ) { $0 }
            }
        }

        result.project.logins = []
        result.secrets = [:]
        let old = base?.project.logins.map(\.id) ?? []
        let here = mine.project.logins.map(\.id)
        let there = theirs.project.logins.map(\.id)
        for login in here + there.filter({ !here.contains($0) }) {
            guard var kept = pick("\(id)/login/\(login)", project: shown,
                                  title: "Test login “\((mine.login(login) ?? theirs.login(login))?.info.label ?? "")”",
                                  base: base?.login(login), mine: mine.login(login), theirs: theirs.login(login),
                                  text: \.text)
            else { continue }
            if !environments.contains(kept.info.environment) { kept.info.environment = environments[0] }
            result.project.logins.append(kept.info)
            result.secrets[login] = kept.secret
        }
        let order = Self.list(base: old, mine: here, theirs: there)
        result.project.logins.sort { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
        return result
    }

    private mutating func pick<T: Equatable>(_ id: String, project: String, title: String, base: T?, mine: T?,
                                             theirs: T?, text: (T) -> String) -> T? {
        if mine == theirs || theirs == base { return mine }
        if mine == base { return theirs }
        guard let mine else { return theirs }
        guard let theirs else { return mine }
        let conflict = SyncConflict(id: id, project: project, title: title, mine: text(mine), theirs: text(theirs))
        switch choices[conflict] {
        case .mine: return mine
        case .theirs: return theirs
        case nil:
            conflicts.append(conflict)
            return mine
        }
    }

    /// Additions and removals from both sides, in this Mac's order.
    private static func list<T: Equatable>(base: [T], mine: [T], theirs: [T]) -> [T] {
        if mine == base { return theirs }
        if theirs == base { return mine }
        return mine.filter { theirs.contains($0) || !base.contains($0) }
            + theirs.filter { !mine.contains($0) && !base.contains($0) }
    }
}

/// One project with its secrets, so it can be compared and merged as a whole.
private struct ProjectState: Equatable {
    struct Login: Equatable {
        var info: TestLogin
        let secret: LoginSecret?

        var text: String {
            [info.label, info.role, info.environment, secret?.username ?? "", secret?.password ?? ""]
                .filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }

    var project: Project
    var values: [String: [String: String]] = [:]
    var secrets: [UUID: LoginSecret] = [:]
    var id: UUID { project.id }

    init(_ project: Project, vault: VaultContents) {
        self.project = project
        for environment in project.environments {
            let saved = vault.values(project: project.id, environment: environment)
                .filter { project.keys.contains($0.key) && !$0.value.isEmpty }
            if !saved.isEmpty { values[environment] = saved }
        }
        for login in project.logins { secrets[login.id] = vault.login(login.id) }
    }

    func login(_ id: UUID) -> Login? {
        project.logins.first { $0.id == id }.map { Login(info: $0, secret: secrets[id]) }
    }

    /// Puts back the environments and keys deleted here that `other` has changed since `base`,
    /// so deleting something on one Mac can't take newer work from another with it.
    mutating func restore(changedIn other: ProjectState, since base: ProjectState) {
        for environment in base.project.environments
        where !project.environments.contains(environment) && other.project.environments.contains(environment) {
            let changed = (other.values[environment] ?? [:]).contains { base.values[environment]?[$0.key] != $0.value }
                || other.project.logins(in: environment).contains { other.login($0.id) != base.login($0.id) }
            if changed { restore(environment: environment, from: base) }
        }
        for key in base.project.keys where !project.keys.contains(key) && other.project.keys.contains(key) {
            let changed = other.values.contains { environment, values in
                values[key] != nil && values[key] != base.values[environment]?[key]
            }
            guard changed else { continue }
            project.keys.append(key)
            for environment in project.environments {
                if let value = base.values[environment]?[key] { values[environment, default: [:]][key] = value }
            }
        }
    }

    mutating func restore(environment: String, from base: ProjectState) {
        guard !project.environments.contains(environment) else { return }
        project.environments.append(environment)
        values[environment] = base.values[environment]
        for login in base.project.logins(in: environment) where self.login(login.id) == nil {
            project.logins.append(login)
            secrets[login.id] = base.secrets[login.id]
        }
    }
}
