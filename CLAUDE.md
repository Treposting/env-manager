# Env Manager (working name)

Native macOS app that manages env values and test logins per project. See README.md for the feature list and current status.

## Rules

- Local only. No servers, accounts or analytics. We never receive user data. The one network request is the update check to GitHub Releases; it must never carry anything from a project.
- Env values, test usernames and passwords go in the Keychain, all in one item (`SecretVault`), so macOS asks once after an update instead of once per value. Project files on disk hold names only (`Project`), never values.
- Never log values or put them in error messages. Mark copied secrets as concealed on the pasteboard (`org.nspasteboard.ConcealedType`).
- Never use real secrets in tests or fixtures.

## Behavior

- Keys belong to the project and values to an environment. A new key appears everywhere, empty until filled.
- On paste or drop: parse, preselect `EnvironmentGuess.guess`, and let the user confirm. Ask when it returns nil. Show which existing values will change before saving.
- An empty value counts as missing.

## Layout

- `Sources/EnvCore`: logic without UI. `Workspace` makes every change and saves names and values together.
- `Sources/EnvManager`: the SwiftUI app. `Update/` is ported from Marquee's updater.
- `site/`: the website, one HTML file laid out as an env file: each section is a KEY=value row, and orange means missing. Move a feature out of its "Missing" row when it ships. Update it when a user-facing feature changes. The Download button must give people the DMG directly; no build-from-source steps on the site. The import demo in it copies the rules of `EnvironmentGuess` and `ImportPlan`. `site/assets/logo.svg` and `scripts/make-icon.swift` share their geometry.
- Releasing and signing: docs/RELEASING.md. Never change the signing certificate or bundle ID.

## Next

1. First release: signing secrets (docs/RELEASING.md)
2. Later: iCloud sync, warning before a secret is committed to Git, Windows

## Conventions

Swift 5 language mode, macOS 13+, no third-party dependencies. Matches Treposting/marquee.

UI follows the current macOS Liquid Glass design: floating controls go on glass through `UI/Surface.swift` (with fallbacks before macOS 26), lists and fields stay plain, and glass is never put on glass.
