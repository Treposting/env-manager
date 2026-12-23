import XCTest
@testable import EnvCore

private final class Memory: SecretStorage {
    var data: Data?
    func read() -> Data? { data }
    func write(_ data: Data) { self.data = data }
}

/// A Mac with its own workspace, starting from another one's content.
private func makeWorkspace(_ content: SyncSnapshot = SyncSnapshot()) throws -> Workspace {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString)/projects.json")
    let workspace = Workspace(file: file, secrets: Memory())
    try workspace.load()
    try workspace.replace(with: content)
    return workspace
}

final class SyncMergeTests: XCTestCase {
    private var base: Workspace!
    private var id: UUID!
    private let login = TestLogin(environment: "staging", label: "Owner", role: "admin")

    override func setUpWithError() throws {
        base = try makeWorkspace()
        id = try base.addProject(name: "Shop").id
        try base.saveKey("A", values: ["production": "a1", "staging": "a2"], project: id)
        try base.saveKey("B", values: ["production": "b1"], project: id)
        try base.saveLogin(login, secret: LoginSecret(username: "fake-user", password: "fake-pass"), project: id)
    }

    /// Changes the same start on two Macs, merges both ways and checks that they agree.
    private func merge(_ mine: (Workspace) throws -> Void, _ theirs: (Workspace) throws -> Void) throws -> Workspace {
        let one = try makeWorkspace(base.snapshot), two = try makeWorkspace(base.snapshot)
        try mine(one)
        try theirs(two)
        let merged = SyncMerge(base: base.snapshot, mine: one.snapshot, theirs: two.snapshot)
        XCTAssertEqual(merged.conflicts, [])
        // The other Mac then takes the result as it is.
        let adopted = SyncMerge(base: two.snapshot, mine: two.snapshot, theirs: merged.result)
        XCTAssertEqual(adopted.result, merged.result)
        return try makeWorkspace(merged.result)
    }

    func testChangesFromBothMacsAreKept() throws {
        let result = try merge({
            try $0.saveKey("A", renaming: "A", values: ["production": "a1-new"], project: id)
            try $0.saveKey("MINE", values: ["staging": "m"], project: id)
            try $0.addProject(name: "Mine")
        }, {
            try $0.saveKey("A", renaming: "A", values: ["staging": "a2-new"], project: id)
            try $0.saveKey("THEIRS", values: ["staging": "t"], project: id)
            try $0.addEnvironment("qa", project: id)
            try $0.addProject(name: "Theirs")
            try $0.renameProject(id, to: "Store")
        })
        let project = try XCTUnwrap(result.project(id))
        XCTAssertEqual(result.projects.map(\.name), ["Store", "Mine", "Theirs"])
        XCTAssertEqual(project.keys, ["A", "B", "MINE", "THEIRS"])
        XCTAssertEqual(project.environments, ["production", "staging", "development", "qa"])
        XCTAssertEqual(result.values(project: id, environment: "production"), ["A": "a1-new", "B": "b1"])
        XCTAssertEqual(result.values(project: id, environment: "staging"), ["A": "a2-new", "MINE": "m", "THEIRS": "t"])
        XCTAssertEqual(result.login(login.id)?.password, "fake-pass")
    }

    func testDeletionsReachTheOtherMac() throws {
        let extra = try base.addProject(name: "Old").id
        let result = try merge({
            try $0.deleteKey("B", project: id)
            try $0.deleteProject(extra)
        }, {
            try $0.deleteEnvironment("staging", project: id)
            try $0.saveKey("C", values: ["production": "c"], project: id)
        })
        let project = try XCTUnwrap(result.project(id))
        XCTAssertEqual(result.projects.count, 1)
        XCTAssertEqual(project.keys, ["A", "C"])
        XCTAssertEqual(project.environments, ["production", "development"])
        XCTAssertEqual(project.logins, [])
        XCTAssertNil(result.login(login.id))
        XCTAssertEqual(result.values(project: id, environment: "production"), ["A": "a1", "C": "c"])
    }

    func testDeletingNeverTakesNewerWorkWithIt() throws {
        // An environment, a key, a login and a project, each deleted on one Mac and changed on the other.
        var result = try merge({ try $0.deleteEnvironment("staging", project: id) },
                               { try $0.saveKey("B", renaming: "B", values: ["staging": "new"], project: id) })
        XCTAssertEqual(result.values(project: id, environment: "staging"), ["A": "a2", "B": "new"])
        XCTAssertEqual(result.login(login.id)?.password, "fake-pass")

        result = try merge({ try $0.saveKey("A", renaming: "A", values: ["production": "new"], project: id) },
                           { try $0.deleteKey("A", project: id) })
        XCTAssertEqual(result.values(project: id, environment: "production"), ["A": "new", "B": "b1"])
        XCTAssertEqual(result.values(project: id, environment: "staging"), ["A": "a2"])

        result = try merge({ try $0.deleteLogin(login.id, project: id) }, {
            try $0.saveLogin(login, secret: LoginSecret(username: "fake-user", password: "new"), project: id)
        })
        XCTAssertEqual(result.login(login.id)?.password, "new")

        result = try merge({ try $0.deleteProject(id) },
                           { try $0.saveKey("C", values: ["production": "c"], project: id) })
        XCTAssertEqual(result.values(project: id, environment: "production"), ["A": "a1", "B": "b1", "C": "c"])
        XCTAssertEqual(result.login(login.id)?.password, "fake-pass")
    }

    func testAProjectNeverEndsUpWithoutEnvironments() throws {
        try base.deleteEnvironment("development", project: id)
        let result = try merge({ try $0.deleteEnvironment("staging", project: id) },
                               { try $0.deleteEnvironment("production", project: id) })
        XCTAssertEqual(result.project(id)?.environments, ["production"])
        XCTAssertEqual(result.values(project: id, environment: "production"), ["A": "a1", "B": "b1"])
    }

    func testTheSameThingChangedTwiceIsAsked() throws {
        let one = try makeWorkspace(base.snapshot), two = try makeWorkspace(base.snapshot)
        try one.saveKey("A", renaming: "A", values: ["production": "mine", "staging": "same"], project: id)
        try two.saveKey("A", renaming: "A", values: ["production": "theirs", "staging": "same"], project: id)
        try one.saveLogin(login, secret: LoginSecret(username: "fake-user", password: "mine"), project: id)
        try two.saveLogin(login, secret: LoginSecret(username: "fake-user", password: "theirs"), project: id)
        let asked = SyncMerge(base: base.snapshot, mine: one.snapshot, theirs: two.snapshot).conflicts
        XCTAssertEqual(asked.map(\.title), ["A in production", "Test login “Owner”"])
        XCTAssertEqual(asked.map(\.project), ["Shop", "Shop"])
        XCTAssertEqual(asked.first?.mine, "mine")
        XCTAssertEqual(asked.first?.theirs, "theirs")

        let decided = SyncMerge(base: base.snapshot, mine: one.snapshot, theirs: two.snapshot,
                                choices: [asked[0]: .theirs, asked[1]: .mine])
        XCTAssertEqual(decided.conflicts, [])
        let result = try makeWorkspace(decided.result)
        XCTAssertEqual(result.values(project: id, environment: "production")["A"], "theirs")
        XCTAssertEqual(result.login(login.id)?.password, "mine")

        // A choice made for one value isn't used for a later one.
        try two.saveKey("A", renaming: "A", values: ["production": "changed again"], project: id)
        XCTAssertEqual(SyncMerge(base: base.snapshot, mine: one.snapshot, theirs: two.snapshot,
                                 choices: [asked[0]: .theirs, asked[1]: .mine]).conflicts.count, 1)
    }

    func testProjectsMadeSeparatelyWithOneNameAreBothKept() throws {
        let one = try makeWorkspace(), two = try makeWorkspace()
        try one.addProject(name: "Shop")
        try two.addProject(name: "shop")
        let result = SyncMerge(base: SyncSnapshot(), mine: one.snapshot, theirs: two.snapshot).result
        XCTAssertEqual(result.projects.map(\.name), ["Shop", "shop 2"])
    }

    func testRandomEditsNeverLoseAValueAndBothMacsAgree() throws {
        // The same edits every time, so a failure can be repeated.
        var random = Seeded(state: 2026)
        var asked = 0
        for _ in 0..<1000 {
            let one = try makeWorkspace(base.snapshot), two = try makeWorkspace(base.snapshot)
            var written: [String] = []
            for (mac, workspace) in [one, two].enumerated() {
                for step in 0..<Int.random(in: 0...4, using: &random) {
                    guard let project = workspace.project(id) else { break }
                    let environment = project.environments.randomElement(using: &random)!
                    switch Int.random(in: 0..<6, using: &random) {
                    case 0: try? workspace.deleteEnvironment(environment, project: id)
                    case 1: if let key = project.keys.randomElement(using: &random) { try workspace.deleteKey(key, project: id) }
                    case 2: try? workspace.renameEnvironment(environment, to: "env-\(mac)-\(step)", project: id)
                    case 3: try workspace.deleteProject(id)
                    default:
                        // Different keys on each Mac, so there's nothing to ask about.
                        try workspace.saveKey("NEW_\(mac)_\(step)", values: [environment: "value-\(mac)-\(step)"], project: id)
                    }
                }
                let kept = workspace.project(id)?.environments.flatMap { workspace.values(project: id, environment: $0).values } ?? []
                written += kept.filter { $0.hasPrefix("value-") }
            }
            var merged = SyncMerge(base: base.snapshot, mine: one.snapshot, theirs: two.snapshot)
            if !merged.conflicts.isEmpty {
                // Both renamed the login's environment, each to something else. That's the only thing to ask about.
                XCTAssertEqual(merged.conflicts.map(\.title), ["Test login “Owner”"])
                asked += 1
                merged = SyncMerge(base: base.snapshot, mine: one.snapshot, theirs: two.snapshot,
                                   choices: [merged.conflicts[0]: asked % 2 == 0 ? .mine : .theirs])
                XCTAssertEqual(merged.conflicts, [])
            }
            let result = try makeWorkspace(merged.result)
            let values = result.project(id)?.environments.flatMap { result.values(project: id, environment: $0).values } ?? []
            for value in written { XCTAssertTrue(values.contains(value), "\(value) was lost") }
            XCTAssertEqual(result.snapshot, merged.result)
            XCTAssertEqual(SyncMerge(base: two.snapshot, mine: two.snapshot, theirs: merged.result).result, merged.result)
        }
        XCTAssertGreaterThan(asked, 0)
    }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

#if canImport(CryptoKit)
final class SyncEngineTests: XCTestCase {
    private var root: URL!
    private var folder: URL { root.appendingPathComponent("cloud") }
    private var file: URL { folder.appendingPathComponent(SyncFile.name) }
    // Making a key is slow on purpose, so the tests share one.
    private static let key = try! SyncKey.new(password: "a fake password")

    private struct Mac {
        let workspace: Workspace
        let engine: SyncEngine

        @discardableResult
        func sync(_ choices: [SyncConflict: SyncSide] = [:]) throws -> [SyncConflict] {
            switch try engine.merge(engine.read(), into: workspace, choices: choices) {
            case .upToDate: return []
            case .write(let version): try engine.write(version); return []
            case .conflicts(let conflicts): return conflicts
            }
        }
    }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func mac(_ name: String) throws -> Mac {
        Mac(workspace: try makeWorkspace(), engine: SyncEngine(folder: folder, copies: root.appendingPathComponent(name), key: Self.key))
    }

    private func value(_ mac: Mac, _ key: String) -> String? {
        mac.workspace.projects.first.flatMap { mac.workspace.values(project: $0.id, environment: "production")[key] }
    }

    func testTwoMacsStayInStep() throws {
        let one = try mac("one"), two = try mac("two")
        let id = try one.workspace.addProject(name: "Shop").id
        try one.workspace.saveKey("A", values: ["production": "fake-value"], project: id)
        try one.sync()
        try two.sync()
        XCTAssertEqual(value(two, "A"), "fake-value")

        try two.workspace.saveKey("A", renaming: "A", values: ["production": "newer"], project: id)
        try two.sync()
        try one.sync()
        XCTAssertEqual(value(one, "A"), "newer")

        // Nothing changed, so nothing is written.
        let before = try Data(contentsOf: file)
        try one.sync()
        try two.sync()
        XCTAssertEqual(try Data(contentsOf: file), before)

        try one.workspace.deleteProject(id)
        try one.sync()
        try two.sync()
        XCTAssertEqual(two.workspace.projects, [])
    }

    func testAnUploadThatLostIsMergedAgain() throws {
        let one = try mac("one"), two = try mac("two")
        let id = try one.workspace.addProject(name: "Shop").id
        try one.sync()
        try two.sync()
        let shared = try Data(contentsOf: file)

        // Both write on top of the same version while offline, and the cloud keeps the second Mac's.
        try one.workspace.saveKey("ONE", values: ["production": "1"], project: id)
        try one.sync()
        try shared.write(to: file)
        try two.workspace.saveKey("TWO", values: ["production": "2"], project: id)
        try two.sync()

        try one.sync()
        try two.sync()
        for mac in [one, two] {
            XCTAssertEqual(value(mac, "ONE"), "1")
            XCTAssertEqual(value(mac, "TWO"), "2")
        }
        XCTAssertEqual(one.workspace.snapshot, two.workspace.snapshot)
    }

    func testAnOlderFileDoesntUndoNewerWork() throws {
        let one = try mac("one")
        let id = try one.workspace.addProject(name: "Shop").id
        try one.sync()
        let old = try Data(contentsOf: file)
        try one.workspace.saveKey("A", values: ["production": "1"], project: id)
        try one.sync()
        try old.write(to: file)
        try one.sync()
        XCTAssertEqual(value(one, "A"), "1")
    }

    func testConflictsWaitForAChoice() throws {
        let one = try mac("one"), two = try mac("two")
        let id = try one.workspace.addProject(name: "Shop").id
        try one.workspace.saveKey("A", values: ["production": "start"], project: id)
        try one.sync()
        try two.sync()
        try one.workspace.saveKey("A", renaming: "A", values: ["production": "one"], project: id)
        try two.workspace.saveKey("A", renaming: "A", values: ["production": "two"], project: id)
        try one.sync()
        let saved = try Data(contentsOf: file)
        let conflicts = try two.sync()
        XCTAssertEqual(conflicts.count, 1)
        XCTAssertEqual(value(two, "A"), "two")
        XCTAssertEqual(try Data(contentsOf: file), saved)

        XCTAssertEqual(try two.sync([conflicts[0]: .mine]), [])
        XCTAssertEqual(try one.sync(), [])
        XCTAssertEqual(value(one, "A"), "two")
    }

    func testTheFileHidesEverythingAndNeedsThePassword() throws {
        let one = try mac("one")
        let id = try one.workspace.addProject(name: "Secret Shop").id
        try one.workspace.saveKey("API_KEY", values: ["production": "fake-value"], project: id)
        try one.workspace.setSyncKey(Self.key)
        try one.sync()
        let copies = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("one"), includingPropertiesForKeys: nil)
        XCTAssertFalse(copies.isEmpty)
        for url in copies + [file] {
            let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            for word in ["Secret Shop", "API_KEY", "fake-value"] { XCTAssertFalse(text.contains(word)) }
        }
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(one.workspace.snapshot), as: UTF8.self).contains("syncKey"))

        XCTAssertEqual(try SyncEngine.key(password: "a fake password", folder: folder), Self.key)
        XCTAssertThrowsError(try SyncEngine.key(password: "another password", folder: folder)) {
            XCTAssertEqual($0 as? SyncError, .wrongPassword)
        }
        XCTAssertThrowsError(try SyncKey.new(password: "short")) { XCTAssertEqual($0 as? SyncError, .shortPassword) }
    }

    func testAMissingOrDamagedFileChangesNothing() throws {
        let one = try mac("one")
        try one.workspace.addProject(name: "Shop")
        try one.sync()
        let good = try Data(contentsOf: file)

        func expect(_ error: SyncError, line: UInt = #line) {
            XCTAssertThrowsError(try one.sync(), line: line) { XCTAssertEqual($0 as? SyncError, error, line: line) }
            XCTAssertEqual(one.workspace.projects.count, 1, line: line)
        }
        try Data("junk".utf8).write(to: file)
        expect(.notASyncFile)
        var changed = try XCTUnwrap(JSONSerialization.jsonObject(with: good) as? [String: Any])
        changed["rounds"] = 200_000
        try JSONSerialization.data(withJSONObject: changed).write(to: file)
        expect(.wrongPassword)
        changed["version"] = 2
        try JSONSerialization.data(withJSONObject: changed).write(to: file)
        expect(.newerVersion)
        try FileManager.default.removeItem(at: file)
        expect(.fileMissing)
        try Data().write(to: folder.appendingPathComponent(".\(SyncFile.name).icloud"))
        XCTAssertTrue(SyncEngine.hasFile(in: folder))
        expect(.downloading)
        try FileManager.default.removeItem(at: folder)
        expect(.folderMissing)
    }

    /// PBKDF2-HMAC-SHA256 with a published test vector, so another app could open the file too.
    func testKeysFollowTheStandard() throws {
        let key = try SyncKey(password: "password", salt: Data("salt".utf8), rounds: 4096).key
        XCTAssertEqual(key.map { String(format: "%02x", $0) }.joined(),
                       "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
    }
}
#endif
