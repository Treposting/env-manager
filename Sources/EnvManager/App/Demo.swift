#if DEBUG
import EnvCore
import Foundation

/// Made-up data for screenshots, kept in memory. Debug builds only: start the app with
/// `ENV_MANAGER_DEMO` set to `values`, `logins`, `import`, `key`, `sync`, `password`, `conflicts` or `empty`.
enum Demo {
    static let screen = ProcessInfo.processInfo.environment["ENV_MANAGER_DEMO"]

    static let importText = """
    NODE_ENV=staging
    DATABASE_URL=postgres://demo:changed@localhost/shop
    REDIS_URL=redis://localhost:6379
    SMTP_HOST=
    """

    static let conflicts = [
        SyncConflict(id: "1", project: "Corner Shop", title: "DATABASE_URL in staging",
                     mine: "postgres://demo:one@localhost/shop", theirs: "postgres://demo:two@localhost/shop"),
        SyncConflict(id: "2", project: "Corner Shop", title: "Test login “Shop owner”",
                     mine: "Shop owner, admin, production, admin@example.com, demo",
                     theirs: "Shop owner, admin, production, owner@example.com, demo"),
    ]

    private final class Memory: SecretStorage {
        var data: Data?
        func read() -> Data? { data }
        func write(_ data: Data) { self.data = data }
    }

    static func workspace() -> Workspace? {
        guard let screen else { return nil }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("demo-\(UUID().uuidString).json")
        let workspace = Workspace(file: file, secrets: Memory())
        guard screen != "empty" else { return workspace }
        do {
            try workspace.load()
            let id = try workspace.addProject(name: "Corner Shop").id
            try workspace.addProject(name: "Weather API")
            let url = "postgres://demo:demo@localhost/shop"
            try workspace.saveKey("NODE_ENV", values: ["production": "production", "staging": "staging", "development": "development"], project: id)
            try workspace.saveKey("DATABASE_URL", values: ["production": url, "staging": url, "development": url], project: id)
            try workspace.saveKey("PAYMENT_KEY", values: ["development": "demo-not-a-real-key"], project: id)
            try workspace.saveKey("SMTP_HOST", values: ["production": "smtp.example.com"], project: id)
            for key in ["API_URL", "SESSION_SECRET", "STORAGE_BUCKET", "MAPS_KEY", "LOG_LEVEL", "SENTRY_DSN"] {
                try workspace.saveKey(key, values: ["production": "demo", "staging": "demo", "development": "demo"], project: id)
            }
            for (label, role) in [("Shop owner", "admin"), ("Regular customer", "customer")] {
                try workspace.saveLogin(TestLogin(environment: "production", label: label, role: role),
                                        secret: LoginSecret(username: "\(role)@example.com", password: "demo"), project: id)
            }
        } catch {
            fatalError("The demo data is invalid")
        }
        return workspace
    }
}
#endif
