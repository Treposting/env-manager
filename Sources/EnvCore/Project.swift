import Foundation

/// A project's environments and the keys they share. Holds names only:
/// values belong in the Keychain, so this is safe to save as plain JSON.
public struct Project: Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var environments: [String]
    /// Every key in the project. Adding one makes it show up in all environments.
    public private(set) var keys: [String]

    public init(name: String, environments: [String] = ["production", "staging", "development"]) {
        id = UUID()
        self.name = name
        self.environments = environments
        keys = []
    }

    public mutating func addKeys(_ newKeys: [String]) {
        for key in newKeys where !keys.contains(key) { keys.append(key) }
    }

    /// Keys with no value, or an empty one, in one environment.
    public func missingKeys(in values: [String: String]) -> [String] {
        keys.filter { (values[$0] ?? "").isEmpty }
    }
}
