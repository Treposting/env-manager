# Env Manager (working name)

Native macOS app that manages env values and test logins per project. See README.md for the feature list and current status.

## Rules

- Local only. No servers, accounts or analytics. We never receive user data.
- Env values and test passwords go in the Keychain. Project files on disk hold names only (`Project`), never values.
- Never log values or put them in error messages. Mark copied secrets as concealed on the pasteboard (`org.nspasteboard.ConcealedType`).
- Never use real secrets in tests or fixtures.

## Behavior

- Keys belong to the project and values to an environment. A new key appears everywhere, empty until filled.
- On paste or drop: parse, preselect `EnvironmentGuess.guess`, and let the user confirm. Ask when it returns nil. Show which existing values will change before saving.
- An empty value counts as missing.

## Next

1. Keychain store for values, keyed by project, environment and key
2. SwiftUI app: project list, environment tabs, key table, paste and drop import, export
3. Test logins
4. Later: iCloud sync, warning before a secret is committed to Git, Windows

## Conventions

Swift 5 language mode, macOS 13+, no third-party dependencies. Matches Treposting/marquee.
