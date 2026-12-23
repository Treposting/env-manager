import Foundation

public struct LoginSecret: Codable, Equatable {
    public var username: String
    public var password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

/// Every secret the app keeps: env values by project, environment and key, and test logins.
public struct VaultContents: Codable, Equatable {
    private var values: [String: [String: [String: String]]] = [:]
    private var logins: [String: LoginSecret] = [:]
    /// Opens the sync file. It stays on this Mac: `SyncSnapshot` leaves it out.
    var syncKey: SyncKey?

    public init() {}

    public func values(project: UUID, environment: String) -> [String: String] {
        values[project.uuidString]?[environment] ?? [:]
    }

    /// An empty value counts as missing, so it's removed rather than stored.
    public mutating func setValue(_ value: String, project: UUID, environment: String, key: String) {
        values[project.uuidString, default: [:]][environment, default: [:]][key] = value.isEmpty ? nil : value
    }

    public func login(_ id: UUID) -> LoginSecret? { logins[id.uuidString] }

    public mutating func setLogin(_ secret: LoginSecret?, id: UUID) { logins[id.uuidString] = secret }

    mutating func renameKey(_ old: String, to new: String, project: UUID) {
        for environment in (values[project.uuidString] ?? [:]).keys {
            let value = values[project.uuidString]?[environment]?.removeValue(forKey: old)
            values[project.uuidString]?[environment]?[new] = value
        }
    }

    mutating func removeKey(_ key: String, project: UUID) {
        for environment in (values[project.uuidString] ?? [:]).keys {
            values[project.uuidString]?[environment]?[key] = nil
        }
    }

    mutating func renameEnvironment(_ old: String, to new: String, project: UUID) {
        let moved = values[project.uuidString]?.removeValue(forKey: old)
        values[project.uuidString]?[new] = moved
    }

    mutating func removeEnvironment(_ environment: String, project: UUID) {
        values[project.uuidString]?[environment] = nil
    }

    mutating func removeProject(_ project: UUID) { values[project.uuidString] = nil }
}

/// Where the encoded vault is kept. The app uses the Keychain; tests use memory.
public protocol SecretStorage {
    /// Nil when nothing was saved yet. Throws when it exists but can't be read, so the
    /// caller never mistakes a locked vault for an empty one and overwrites it.
    func read() throws -> Data?
    func write(_ data: Data) throws
}
