import Foundation

/// What opens the sync file: a key made from the user's password. The password isn't kept.
public struct SyncKey: Codable, Equatable {
    let salt: Data
    let rounds: Int
    let key: Data
}

public enum SyncError: LocalizedError, Equatable {
    case shortPassword
    case wrongPassword
    case newerVersion
    case notASyncFile
    case folderMissing
    case fileMissing
    case downloading
    case cryptoFailed

    public var errorDescription: String? {
        switch self {
        case .shortPassword: return "Use at least \(SyncFile.minimumPassword) characters."
        case .wrongPassword: return "That password doesn't open the sync file."
        case .newerVersion: return "The sync file was made by a newer version of Env Manager. Update the app on this Mac."
        case .notASyncFile: return "The sync file is damaged or isn't from Env Manager. Nothing was changed."
        case .folderMissing: return "The sync folder can't be found. Your projects are safe on this Mac."
        case .fileMissing:
            return "The sync file is no longer in its folder. Your projects are safe on this Mac. To start again, turn sync off and set it up."
        case .downloading: return "The sync file is still downloading. Env Manager will try again soon."
        case .cryptoFailed: return "The sync file couldn't be encrypted. Nothing was changed."
        }
    }
}
