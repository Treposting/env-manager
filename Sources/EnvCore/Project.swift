import Foundation

/// A test account's place in a project. The username and password are secrets and live in the
/// Keychain (`LoginSecret`), so only the label and role are here.
public struct TestLogin: Codable, Equatable, Identifiable {
    public let id: UUID
    public var environment: String
    /// What the account is for, such as "Shop owner".
    public var label: String
    public var role: String

    public init(id: UUID = UUID(), environment: String, label: String, role: String = "") {
        self.id = id
        self.environment = environment
        self.label = label
        self.role = role
    }
}

/// A project's environments and the keys they share. Holds names only:
/// values belong in the Keychain, so this is safe to save as plain JSON.
public struct Project: Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public internal(set) var environments: [String]
    /// Every key in the project. Adding one makes it show up in all environments.
    public internal(set) var keys: [String]
    public internal(set) var logins: [TestLogin]

    public init(name: String, environments: [String] = ["production", "staging", "development"]) {
        id = UUID()
        self.name = name
        self.environments = environments
        keys = []
        logins = []
    }

    public mutating func addKeys(_ newKeys: [String]) {
        for key in newKeys where !keys.contains(key) { keys.append(key) }
    }

    /// Keys with no value, or an empty one, in one environment.
    public func missingKeys(in values: [String: String]) -> [String] {
        keys.filter { (values[$0] ?? "").isEmpty }
    }

    public func logins(in environment: String) -> [TestLogin] {
        logins.filter { $0.environment == environment }
    }

    /// The project's own name for a guessed environment, so a guess of "production" finds one
    /// called "Prod". Nil when the project has no such environment.
    public func environment(matching guess: String?) -> String? {
        guard let guess else { return nil }
        return environments.first { $0.lowercased() == guess }
            ?? environments.first { EnvironmentGuess.canonicalName($0) == guess }
    }
}
