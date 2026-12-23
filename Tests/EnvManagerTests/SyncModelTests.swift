import EnvCore
import XCTest
@testable import EnvManager

private final class Memory: SecretStorage {
    var data: Data?
    func read() -> Data? { data }
    func write(_ data: Data) { self.data = data }
}

/// Two copies of the app's sync, sharing one folder.
@MainActor
final class SyncModelTests: XCTestCase {
    private var root: URL!
    private var folder: URL { root.appendingPathComponent("cloud") }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Preferences.syncFolder = nil
    }

    override func tearDown() async throws {
        Preferences.syncFolder = nil
        try? FileManager.default.removeItem(at: root)
    }

    private func mac(_ name: String) -> (app: AppModel, sync: SyncModel) {
        let folder = root.appendingPathComponent(name)
        let app = AppModel(workspace: Workspace(file: folder.appendingPathComponent("projects.json"), secrets: Memory()))
        let sync = SyncModel(app: app, copies: folder.appendingPathComponent("Sync"))
        app.load()
        return (app, sync)
    }

    private func wait(_ what: String, line: UInt = #line, until done: () -> Bool) async throws {
        for _ in 0..<150 where !done() { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertTrue(done(), "Timed out: \(what)", line: line)
    }

    private func value(_ app: AppModel) -> String? {
        app.projects.first.flatMap { app.workspace.values(project: $0.id, environment: "production")["A"] }
    }

    func testSyncsChangesAsksAboutConflictsAndSavesBeforeQuitting() async throws {
        let one = mac("one"), two = mac("two")
        try one.app.change { workspace in
            let id = try workspace.addProject(name: "Shop").id
            try workspace.saveKey("A", values: ["production": "first"], project: id)
        }
        let id = one.app.projects[0].id
        try await one.sync.turnOn(folder: folder, password: "a fake password")
        try await wait("the first file") { SyncEngine.hasFile(in: folder) }

        do {
            try await two.sync.turnOn(folder: folder, password: "the wrong password")
            XCTFail("A wrong password was accepted")
        } catch { XCTAssertEqual(error as? SyncError, .wrongPassword) }
        XCTAssertNil(two.app.workspace.syncKey)
        try await two.sync.turnOn(folder: folder, password: "a fake password")
        try await wait("the second Mac") { value(two.app) == "first" }
        XCTAssertEqual(two.app.selection, id)

        // A change is saved by itself, and picked up by the other Mac.
        try two.app.change { try $0.saveKey("A", renaming: "A", values: ["production": "second"], project: id) }
        try await wait("the change") { one.sync.syncNow(); return value(one.app) == "second" }

        // Both change it. The one that saves last has to choose.
        try one.app.change { try $0.saveKey("A", renaming: "A", values: ["production": "mine"], project: id) }
        let before = try Data(contentsOf: folder.appendingPathComponent(SyncFile.name))
        try await wait("the save") { (try? Data(contentsOf: folder.appendingPathComponent(SyncFile.name))) != before }
        try two.app.change { try $0.saveKey("A", renaming: "A", values: ["production": "theirs"], project: id) }
        try await wait("the question") { two.sync.conflicts.count == 1 }
        XCTAssertEqual(value(two.app), "theirs")
        two.sync.resolve([two.sync.conflicts[0]: .theirs])
        try await wait("the choice") { two.sync.conflicts.isEmpty }
        XCTAssertEqual(value(two.app), "mine")

        // Quitting right after a change still saves it.
        try two.app.change { try $0.saveKey("A", renaming: "A", values: ["production": "last"], project: id) }
        var finished = 0
        XCTAssertTrue(two.sync.finishBeforeQuitting { finished += 1 })
        try await wait("quitting") { finished > 0 }
        try await wait("the last change") { one.sync.syncNow(); return value(one.app) == "last" }
        XCTAssertEqual(finished, 1)

        // Turning it off keeps the projects here and the file there.
        one.sync.turnOff()
        XCTAssertFalse(one.sync.isOn)
        XCTAssertNil(one.app.workspace.syncKey)
        XCTAssertEqual(value(one.app), "last")
        XCTAssertTrue(SyncEngine.hasFile(in: folder))
    }
}
