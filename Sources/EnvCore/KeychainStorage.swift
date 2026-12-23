#if canImport(Security)
import Foundation
import Security

public struct KeychainError: LocalizedError {
    public let status: OSStatus

    public var errorDescription: String? {
        switch status {
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed:
            return "macOS didn't give access to the Keychain. Try again and choose Always Allow when it asks."
        default:
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "Error \(status)"
            return "The Keychain couldn't be used. \(detail)"
        }
    }
}

/// Keeps the whole vault in one Keychain item. macOS ties an item's permission to the exact
/// build of an app that isn't signed with an Apple Developer ID, so it asks again after an
/// update. With one item that's a single prompt instead of one for every value.
public struct KeychainStorage: SecretStorage {
    private let service: String
    private let account = "vault"

    public init(service: String) { self.service = service }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    public func read() throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return data
    }

    public func write(_ data: Data) throws {
        let change = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, change as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = "Env Manager"
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}
#endif
