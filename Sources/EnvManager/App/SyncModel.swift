import AppKit
import EnvCore

/// Runs sync: soon after a change, when the app comes to the front, and every minute.
@MainActor
final class SyncModel: ObservableObject {
    static let shared = SyncModel(app: .shared, copies: AppModel.folder.appendingPathComponent("Sync", isDirectory: true))

    enum Status: Equatable {
        case waiting, syncing
        case synced(Date)
        case needsPassword
        case failed(String)
    }

    @Published private(set) var status = Status.waiting
    @Published private(set) var conflicts: [SyncConflict] = []
    @Published private(set) var folder = Preferences.syncFolder
    private let app: AppModel
    private let copies: URL
    /// Nothing is merged under an open sheet, so give the one that asked for a sync time to close.
    private static let sheetClosing = 0.6
    private var isRunning = false
    /// Something changed that isn't in the file yet.
    private var isPending = false
    private var choices: [SyncConflict: SyncSide] = [:]
    private var delay: Task<Void, Never>?
    private var timer: Timer?

    init(app: AppModel, copies: URL) {
        self.app = app
        self.copies = copies
        #if DEBUG
        if Demo.screen == "sync" || Demo.screen == "conflicts" {
            folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Env")
            status = .synced(Date())
            if Demo.screen == "conflicts" { conflicts = Demo.conflicts }
        }
        #endif
        app.onChange = { [weak self] in self?.changed() }
    }

    var isOn: Bool { folder != nil }

    /// Something the user has to look at, for the sidebar.
    var problem: String? {
        switch status {
        case .failed(let message): return message
        case .needsPassword: return "The sync file has another password now. Enter it in Settings to keep syncing."
        default: return nil
        }
    }

    func start() {
        #if DEBUG
        guard Demo.screen == nil else { return }
        #endif
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in SyncModel.shared.syncNow() }
        }
        let timer = Timer(timeInterval: 60, repeats: true) { _ in
            Task { @MainActor in SyncModel.shared.syncNow() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: - Turning on and off

    /// Starts syncing with a folder, making the file or opening the one that's there.
    func turnOn(folder: URL, password: String) async throws {
        guard app.phase == .ready else { throw WorkspaceError.notLoaded }
        let key = try await Task.detached { try SyncEngine.key(password: password, folder: folder) }.value
        try SyncEngine.removeCopies(copies)
        try app.workspace.setSyncKey(key)
        Preferences.syncFolder = folder
        self.folder = folder
        conflicts = []
        choices = [:]
        isPending = true
        status = .waiting
        runAfter(Self.sheetClosing) { self.syncNow() }
    }

    /// Stops syncing. The projects stay on this Mac and the file stays in its folder.
    func turnOff() {
        do {
            try app.workspace.setSyncKey(nil)
            try SyncEngine.removeCopies(copies)
        } catch {
            app.problem = error.localizedDescription
            return
        }
        Preferences.syncFolder = nil
        folder = nil
        conflicts = []
        choices = [:]
        isPending = false
        status = .waiting
    }

    // MARK: - Syncing

    private func changed() {
        guard isOn else { return }
        isPending = true
        delay?.cancel()
        delay = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if !Task.isCancelled { syncNow() }
        }
    }

    func syncNow() { Task { await sync() } }

    func resolve(_ choices: [SyncConflict: SyncSide]) {
        self.choices = choices
        runAfter(Self.sheetClosing) { self.syncNow() }
    }

    private func sync() async {
        #if DEBUG
        guard Demo.screen == nil else { return }
        #endif
        guard let folder, app.phase == .ready, !isRunning else { return }
        guard let key = app.workspace.syncKey else { status = .needsPassword; return }
        isRunning = true
        defer { isRunning = false }
        if case .synced = status {} else { status = .syncing }
        let engine = SyncEngine(folder: folder, copies: copies, key: key)
        do {
            let theirs = try await Task.detached { try engine.read() }.value
            // An open sheet holds values from before the merge and could save them over newer ones.
            // Sync may also have been turned off, or set up again, while the file was read.
            guard app.workspace.syncKey == key, self.folder == folder else { return }
            guard !Self.isSheetOpen else { status = .waiting; return }
            isPending = false
            switch try app.merge(theirs, with: engine, choices: choices) {
            case .upToDate:
                break
            case .write(let version):
                do {
                    try await Task.detached { try engine.write(version) }.value
                } catch {
                    isPending = true
                    throw error
                }
            case .conflicts(let found):
                isPending = true
                conflicts = found
                status = .waiting
                return
            }
            guard self.folder == folder else { return }
            conflicts = []
            choices = [:]
            status = .synced(Date())
        } catch SyncError.wrongPassword {
            status = .needsPassword
        } catch SyncError.downloading {
            status = .waiting
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private static var isSheetOpen: Bool {
        NSApplication.shared.modalWindow != nil || NSApplication.shared.windows.contains { $0.attachedSheet != nil }
    }

    // MARK: - Quitting

    /// Saves the last changes before the app quits, without holding it up for more than 5 seconds.
    /// False when there's nothing to wait for.
    func finishBeforeQuitting(_ done: @escaping @MainActor () -> Void) -> Bool {
        guard isOn, isPending || isRunning, conflicts.isEmpty, !Self.isSheetOpen else { return false }
        delay?.cancel()
        let end = Date().addingTimeInterval(5)
        Task {
            let work = Task {
                while isRunning, Date() < end { try? await Task.sleep(nanoseconds: 100_000_000) }
                if isPending { await sync() }
            }
            let limit = Task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if !Task.isCancelled { done() }
            }
            await work.value
            if Date() < end {
                limit.cancel()
                done()
            }
        }
        return true
    }
}
