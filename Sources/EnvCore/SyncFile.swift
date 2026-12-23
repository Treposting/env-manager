import Foundation

public enum SyncFile {
    public static let name = "Env Manager Sync.envsync"
    /// The file can end up on someone else's server, so its password has to hold out against guessing.
    public static let minimumPassword = 12
}

#if canImport(CryptoKit)
import CommonCrypto
import CryptoKit

/// The encrypted file: a readable header saying how to make the key, then AES-GCM data.
/// The header is authenticated too, so a changed file never opens.
struct SealedFile: Codable {
    static let format = "env-manager-sync"
    static let rounds = 600_000

    var format = SealedFile.format
    var version = 1
    let salt: Data
    let rounds: Int
    let data: Data

    static func read(_ data: Data) throws -> SealedFile {
        struct Header: Decodable { let format: String; let version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == format else {
            throw SyncError.notASyncFile
        }
        guard header.version == 1 else { throw SyncError.newerVersion }
        guard let file = try? JSONDecoder().decode(SealedFile.self, from: data),
              file.salt.count >= 16, (100_000...10_000_000).contains(file.rounds) else { throw SyncError.notASyncFile }
        return file
    }

    static func seal(_ content: Data, with key: SyncKey) throws -> Data {
        guard let box = try? AES.GCM.seal(content, using: SymmetricKey(data: key.key), authenticating: header(key.salt, key.rounds)),
              let combined = box.combined else { throw SyncError.cryptoFailed }
        return try JSONEncoder().encode(SealedFile(salt: key.salt, rounds: key.rounds, data: combined))
    }

    func open(with key: SyncKey) throws -> Data {
        guard key.salt == salt, key.rounds == rounds,
              let box = try? AES.GCM.SealedBox(combined: data),
              let content = try? AES.GCM.open(box, using: SymmetricKey(data: key.key), authenticating: Self.header(salt, rounds))
        else { throw SyncError.wrongPassword }
        return content
    }

    private static func header(_ salt: Data, _ rounds: Int) -> Data {
        Data("\(format)/1/\(rounds)/".utf8) + salt
    }
}

extension SyncKey {
    /// A key for a new sync file.
    static func new(password: String) throws -> SyncKey {
        guard password.count >= SyncFile.minimumPassword else { throw SyncError.shortPassword }
        let salt = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        return try SyncKey(password: password, salt: salt, rounds: SealedFile.rounds)
    }

    init(password: String, salt: Data, rounds: Int) throws {
        // The same password can be typed as different bytes ("é"), so use one form everywhere.
        let password = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var key = [UInt8](repeating: 0, count: 32)
        let status = password.withUnsafeBufferPointer { password in
            password.withMemoryRebound(to: CChar.self) { password in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password.baseAddress, password.count,
                                     [UInt8](salt), salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                     UInt32(rounds), &key, key.count)
            }
        }
        guard status == kCCSuccess else { throw SyncError.cryptoFailed }
        self.init(salt: salt, rounds: rounds, key: Data(key))
    }
}
#endif
