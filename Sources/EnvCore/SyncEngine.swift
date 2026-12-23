#if canImport(CryptoKit)
import Foundation

/// One saved version of everything, and the versions it grew from (newest first).
public struct SyncVersion: Codable {
    let revision: UUID
    let ancestors: [UUID]
    let content: SyncSnapshot
}

/// Keeps a workspace in step with an encrypted file in a folder that something else syncs.
///
/// Two Macs can write at the same moment, and iCloud Drive or Dropbox then keeps only one file.
/// Each version names its ancestors, and each Mac holds encrypted copies of the versions it has
/// merged. A Mac whose file lost finds the last version both had, merges again and saves again.
public struct SyncEngine {
    public enum Outcome {
        case upToDate
        /// Merged into the workspace. Pass this to `write`.
        case write(SyncVersion)
        /// Nothing was changed. Merge again with a choice for each.
        case conflicts([SyncConflict])
    }

    private static let copiesKept = 30
    private static let ancestorsKept = 500

    private let folder: URL
    private let copies: URL
    private let key: SyncKey
    private var file: URL { folder.appendingPathComponent(SyncFile.name) }

    /// `copies` is a folder on this Mac for the encrypted copies.
    public init(folder: URL, copies: URL, key: SyncKey) {
        self.folder = folder
        self.copies = copies
        self.key = key
    }

    // MARK: - Setting up

    /// True when the folder already has a sync file, even one that isn't downloaded yet.
    public static func hasFile(in folder: URL) -> Bool {
        let file = folder.appendingPathComponent(SyncFile.name)
        return FileManager.default.fileExists(atPath: file.path)
            || FileManager.default.fileExists(atPath: placeholder(file).path)
    }

    /// The key for this folder's file, or for a new one when there's no file yet. Slow on purpose.
    public static func key(password: String, folder: URL) throws -> SyncKey {
        guard let data = try contents(of: folder) else { return try SyncKey.new(password: password) }
        let sealed = try SealedFile.read(data)
        let key = try SyncKey(password: password, salt: sealed.salt, rounds: sealed.rounds)
        _ = try sealed.open(with: key)
        return key
    }

    // MARK: - Syncing

    /// The version in the folder, or nil when this Mac should make the first one.
    public func read() throws -> SyncVersion? {
        guard let data = try Self.contents(of: folder) else {
            if held.isEmpty { return nil }
            throw SyncError.fileMissing
        }
        return try decode(data)
    }

    /// Merges a version into the workspace. Reads and changes the workspace in one go, so call it
    /// where the workspace is used.
    public func merge(_ theirs: SyncVersion?, into workspace: Workspace,
                      choices: [SyncConflict: SyncSide] = [:]) throws -> Outcome {
        let mine = workspace.snapshot
        guard let theirs else { return .write(version(of: mine, after: [])) }
        let line = [theirs.revision] + theirs.ancestors
        let merge = SyncMerge(base: lastShared(line), mine: mine, theirs: theirs.content, choices: choices)
        guard merge.conflicts.isEmpty else { return .conflicts(merge.conflicts) }
        if merge.result != mine { try workspace.replace(with: merge.result) }
        // Only now does this Mac have everything in that version.
        try hold(theirs)
        return merge.result == theirs.content ? .upToDate : .write(version(of: merge.result, after: line))
    }

    public func write(_ version: SyncVersion) throws {
        let data = try SealedFile.seal(JSONEncoder().encode(version), with: key)
        guard Self.isFolder(folder) else { throw SyncError.folderMissing }
        try Self.coordinate { coordinator, error in
            coordinator.coordinate(writingItemAt: file, options: .forReplacing, error: error) { url in
                try data.write(to: url, options: .atomic)
            }
        }
        try hold(version)
    }

    /// Forgets the copies kept on this Mac, when sync is turned off or set up again.
    public static func removeCopies(_ copies: URL) throws {
        if FileManager.default.fileExists(atPath: copies.path) { try FileManager.default.removeItem(at: copies) }
    }

    // MARK: - Versions

    private func version(of content: SyncSnapshot, after line: [UUID]) -> SyncVersion {
        let ancestors = line + held.filter { !line.contains($0) }
        return SyncVersion(revision: UUID(), ancestors: Array(ancestors.prefix(Self.ancestorsKept)), content: content)
    }

    /// The newest version in `line` that this Mac also had. Without one, everything counts as
    /// added, so differences are asked about and nothing is deleted.
    private func lastShared(_ line: [UUID]) -> SyncSnapshot {
        for revision in line {
            if let data = try? Data(contentsOf: copy(revision)), let version = try? decode(data) { return version.content }
        }
        return SyncSnapshot()
    }

    private func decode(_ data: Data) throws -> SyncVersion {
        let content = try SealedFile.read(data).open(with: key)
        // The decoding error can quote what it was reading, so it isn't passed on.
        guard let version = try? JSONDecoder().decode(SyncVersion.self, from: content) else { throw SyncError.notASyncFile }
        return version
    }

    private func copy(_ revision: UUID) -> URL { copies.appendingPathComponent("\(revision.uuidString).envsync") }

    private var heldFiles: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: copies, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let date = { (url: URL) in (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return files.filter { $0.pathExtension == "envsync" }.sorted { date($0) > date($1) }
    }

    /// Versions this Mac has merged, newest first.
    private var held: [UUID] { heldFiles.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) } }

    private func hold(_ version: SyncVersion) throws {
        guard !FileManager.default.fileExists(atPath: copy(version.revision).path) else { return }
        try FileManager.default.createDirectory(at: copies, withIntermediateDirectories: true)
        try SealedFile.seal(JSONEncoder().encode(version), with: key).write(to: copy(version.revision), options: .atomic)
        for old in heldFiles.dropFirst(Self.copiesKept) { try? FileManager.default.removeItem(at: old) }
    }

    // MARK: - The folder

    private static func isFolder(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// What iCloud Drive leaves in place of a file it hasn't downloaded, before macOS 14.
    private static func placeholder(_ file: URL) -> URL {
        file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).icloud")
    }

    /// The sync file's bytes, or nil when there's none. A file that's still in the cloud is not
    /// "none": taking it for that would start a second one next to it.
    private static func contents(of folder: URL) throws -> Data? {
        guard isFolder(folder) else { throw SyncError.folderMissing }
        let file = folder.appendingPathComponent(SyncFile.name)
        if !FileManager.default.fileExists(atPath: file.path) {
            guard FileManager.default.fileExists(atPath: placeholder(file).path) else { return nil }
            try? FileManager.default.startDownloadingUbiquitousItem(at: file)
            throw SyncError.downloading
        }
        var data: Data?
        try coordinate { coordinator, error in
            coordinator.coordinate(readingItemAt: file, options: [], error: error) { data = try Data(contentsOf: $0) }
        }
        return data
    }

    /// Runs one coordinated access, passing on whichever error comes up.
    private static func coordinate(_ body: (Coordinator, NSErrorPointer) -> Void) throws {
        var problem: NSError?
        let coordinator = Coordinator()
        body(coordinator, &problem)
        if let error = coordinator.failure ?? problem { throw error }
    }

    /// NSFileCoordinator with accessors that can throw.
    private final class Coordinator {
        private let coordinator = NSFileCoordinator()
        private(set) var failure: Error?

        func coordinate(writingItemAt url: URL, options: NSFileCoordinator.WritingOptions, error: NSErrorPointer, by body: (URL) throws -> Void) {
            coordinator.coordinate(writingItemAt: url, options: options, error: error) { url in
                do { try body(url) } catch { failure = error }
            }
        }

        func coordinate(readingItemAt url: URL, options: NSFileCoordinator.ReadingOptions, error: NSErrorPointer, by body: (URL) throws -> Void) {
            coordinator.coordinate(readingItemAt: url, options: options, error: error) { url in
                do { try body(url) } catch { failure = error }
            }
        }
    }
}
#endif
