import XCTest
@testable import EnvCore

private final class MemoryStorage: SecretStorage {
    var data: Data?
    var fails = false
    struct Failure: Error {}

    func read() throws -> Data? {
        if fails { throw Failure() }
        return data
    }

    func write(_ data: Data) throws {
        if fails { throw Failure() }
        self.data = data
    }
}

final class WorkspaceTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appendingPathComponent("data/projects.json") }
    private let secrets = MemoryStorage()

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("env-manager-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func open() throws -> Workspace {
        let workspace = Workspace(file: file, secrets: secrets)
        try workspace.load()
        return workspace
    }

    func testValuesSurviveReloadAndStayOutOfTheProjectFile() throws {
        let workspace = try open()
        let id = try workspace.addProject(name: " Shop ").id
        try workspace.saveKey("API_KEY", values: ["production": "fake-value-1"], project: id)
        try workspace.saveLogin(TestLogin(environment: "staging", label: "Owner", role: "admin"),
                                secret: LoginSecret(username: "fake-user", password: "fake-pass"), project: id)

        let reopened = try open()
        let project = try XCTUnwrap(reopened.project(id))
        XCTAssertEqual(project.name, "Shop")
        XCTAssertEqual(reopened.values(project: id, environment: "production"), ["API_KEY": "fake-value-1"])
        XCTAssertEqual(reopened.missingKeys(project: project, environment: "staging"), ["API_KEY"])
        XCTAssertEqual(reopened.login(project.logins[0].id)?.password, "fake-pass")

        let saved = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(saved.contains("API_KEY"))
        for secret in ["fake-value-1", "fake-user", "fake-pass"] { XCTAssertFalse(saved.contains(secret)) }
    }

    func testOpensAVaultFromBeforeSync() throws {
        secrets.data = Data(#"{"values":{},"logins":{}}"#.utf8)
        XCTAssertNil(try open().syncKey)
    }

    func testUnreadableSecretsAreNeverOverwritten() throws {
        try open().addProject(name: "Shop")
        secrets.data = Data("damaged".utf8)
        let workspace = Workspace(file: file, secrets: secrets)
        XCTAssertThrowsError(try workspace.load()) { XCTAssertEqual($0 as? WorkspaceError, .damagedVault) }
        XCTAssertThrowsError(try workspace.addProject(name: "Other")) {
            XCTAssertEqual($0 as? WorkspaceError, .notLoaded)
        }
        XCTAssertEqual(secrets.data, Data("damaged".utf8))
    }

    func testDamagedProjectFileIsKept() throws {
        try open().addProject(name: "Shop")
        try "not json".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try open()) { XCTAssertEqual($0 as? WorkspaceError, .damagedProjects) }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "not json")
    }

    func testFailedSaveChangesNothing() throws {
        let workspace = try open()
        let id = try workspace.addProject(name: "Shop").id
        secrets.fails = true
        XCTAssertThrowsError(try workspace.saveKey("A", values: ["production": "1"], project: id))
        XCTAssertEqual(workspace.project(id)?.keys, [])
        secrets.fails = false

        // The project file can't be written: the secrets go back to what they were.
        try workspace.saveKey("A", values: ["production": "1"], project: id)
        let folder = file.deletingLastPathComponent()
        try FileManager.default.removeItem(at: folder)
        try "in the way".write(to: folder, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try workspace.saveKey("B", values: ["production": "2"], project: id))
        let contents = try JSONDecoder().decode(VaultContents.self, from: XCTUnwrap(secrets.data))
        XCTAssertEqual(contents.values(project: id, environment: "production"), ["A": "1"])
        XCTAssertEqual(workspace.values(project: id, environment: "production"), ["A": "1"])
    }

    func testRenamingAndDeletingKeys() throws {
        let workspace = try open()
        let id = try workspace.addProject(name: "Shop").id
        try workspace.saveKey("A", values: ["production": "1", "staging": "2"], project: id)
        try workspace.saveKey("B", values: [:], project: id)
        XCTAssertThrowsError(try workspace.saveKey("A", values: [:], project: id))
        XCTAssertThrowsError(try workspace.saveKey("B", renaming: "A", values: [:], project: id))
        XCTAssertThrowsError(try workspace.saveKey("1 bad", values: [:], project: id))

        try workspace.saveKey("C", renaming: "A", values: ["staging": ""], project: id)
        XCTAssertEqual(workspace.project(id)?.keys, ["C", "B"])
        XCTAssertEqual(workspace.values(project: id, environment: "production"), ["C": "1"])
        XCTAssertEqual(workspace.values(project: id, environment: "staging"), [:])

        try workspace.deleteKey("C", project: id)
        XCTAssertEqual(workspace.project(id)?.keys, ["B"])
        XCTAssertEqual(workspace.values(project: id, environment: "production"), [:])
    }

    func testRenamingAndDeletingEnvironments() throws {
        let workspace = try open()
        let id = try workspace.addProject(name: "Shop").id
        try workspace.saveKey("A", values: ["production": "1"], project: id)
        let login = TestLogin(environment: "production", label: "Owner")
        try workspace.saveLogin(login, secret: LoginSecret(username: "u", password: "p"), project: id)

        XCTAssertThrowsError(try workspace.addEnvironment("Staging", project: id))
        try workspace.renameEnvironment("production", to: "live", project: id)
        XCTAssertEqual(workspace.project(id)?.environments, ["live", "staging", "development"])
        XCTAssertEqual(workspace.values(project: id, environment: "live"), ["A": "1"])
        XCTAssertEqual(workspace.project(id)?.logins(in: "live").map(\.label), ["Owner"])

        try workspace.deleteEnvironment("live", project: id)
        XCTAssertNil(workspace.login(login.id))
        XCTAssertEqual(workspace.values(project: id, environment: "live"), [:])
        try workspace.deleteEnvironment("staging", project: id)
        XCTAssertThrowsError(try workspace.deleteEnvironment("development", project: id))
    }

    func testDeletingAProjectRemovesItsSecrets() throws {
        let workspace = try open()
        let id = try workspace.addProject(name: "Shop").id
        try workspace.saveKey("A", values: ["production": "fake-value"], project: id)
        try workspace.saveLogin(TestLogin(environment: "production", label: "Owner"),
                                secret: LoginSecret(username: "u", password: "fake-pass"), project: id)
        try workspace.deleteProject(id)
        let saved = String(decoding: try XCTUnwrap(secrets.data), as: UTF8.self)
        XCTAssertFalse(saved.contains("fake-value"))
        XCTAssertFalse(saved.contains("fake-pass"))
    }

    func testImportShowsChangesAndNeverClearsAValue() throws {
        let workspace = try open()
        let id = try workspace.addProject(name: "Shop").id
        try workspace.saveKey("SAME", values: ["production": "1"], project: id)
        try workspace.saveKey("OLD", values: ["production": "2"], project: id)
        try workspace.saveKey("KEEP", values: ["production": "3"], project: id)
        try workspace.saveKey("FILL", values: [:], project: id)
        let entries = EnvFile.parse("SAME=1\nOLD=new\nKEEP=\nFILL=4\nNEW=5\nNEW_EMPTY=")

        let project = try XCTUnwrap(workspace.project(id))
        let plan = workspace.plan(entries, project: project, environment: "production")
        XCTAssertEqual(plan.rows.map(\.change), [.same, .replace(old: "2"), .keepExisting, .add, .add, .addEmpty])
        XCTAssertEqual(plan.replacedCount, 1)
        XCTAssertTrue(plan.changesAnything)

        try workspace.importEntries(entries, project: id, environment: "production")
        XCTAssertEqual(workspace.values(project: id, environment: "production"),
                       ["SAME": "1", "OLD": "new", "KEEP": "3", "FILL": "4", "NEW": "5"])
        let updated = try XCTUnwrap(workspace.project(id))
        XCTAssertEqual(workspace.missingKeys(project: updated, environment: "production"), ["NEW_EMPTY"])
        XCTAssertFalse(workspace.plan(entries, project: updated, environment: "production").changesAnything)
        XCTAssertEqual(workspace.export(project: updated, environment: "production"),
                       "SAME=1\nOLD=new\nKEEP=3\nFILL=4\nNEW=5\nNEW_EMPTY=\n")
    }

    func testGuessMatchesTheProjectsOwnName() {
        let project = Project(name: "Shop", environments: ["Prod", "Development"])
        XCTAssertEqual(project.environment(matching: "production"), "Prod")
        XCTAssertEqual(project.environment(matching: "development"), "Development")
        XCTAssertNil(project.environment(matching: "staging"))
        XCTAssertNil(project.environment(matching: nil))
    }

    #if canImport(Security)
    func testKeychainRoundTrip() throws {
        let storage = KeychainStorage(service: "io.github.treposting.env-manager.tests.\(UUID().uuidString)")
        defer { try? storage.delete() }
        XCTAssertNil(try storage.read())
        try storage.write(Data("fake one".utf8))
        try storage.write(Data("fake two".utf8))
        XCTAssertEqual(try storage.read(), Data("fake two".utf8))
        try storage.delete()
        XCTAssertNil(try storage.read())
    }
    #endif
}
