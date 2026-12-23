# Env Manager (working name)

A native Mac app for developers that keeps each project's env values and test logins in one place. Everything stays on your Mac: no server, no account.

## Status

Early. The core library exists: reading and writing `.env` text, guessing the environment, and finding missing keys. There is no app window yet.

## Planned for version one

- Projects, each with environments such as production, staging and development
- Add a key once and it appears in every environment, with an empty value to fill in
- Paste a whole `.env` or drop the file in; the app splits it and suggests the environment
- A warning when a key has no value in one of the environments
- Copy or export an environment as a `.env` file
- Test logins per project and environment: email or username, password and role, each with one-click copy

## Develop

Needs a Mac with Xcode 26. Run `swift test`.
