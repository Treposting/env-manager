import Foundation

public enum EnvironmentGuess {
    private static let hints = ["NODE_ENV", "APP_ENV", "ENVIRONMENT"]
    private static let aliases = [
        "dev": "development", "development": "development", "local": "development",
        "stage": "staging", "staging": "staging",
        "prod": "production", "production": "production",
    ]

    /// The environment a pasted set seems to belong to, or nil when the app should ask.
    /// Conflicting hints return nil too: a staging server often runs with
    /// NODE_ENV=production and says "staging" in APP_ENV.
    public static func guess(from entries: [EnvEntry]) -> String? {
        let found = Set(entries
            .filter { hints.contains($0.key) }
            .compactMap { canonicalName($0.value) })
        return found.count == 1 ? found.first : nil
    }

    /// "Prod" and "production" both give "production". Nil for a name it doesn't know.
    public static func canonicalName(_ name: String) -> String? { aliases[name.lowercased()] }
}
