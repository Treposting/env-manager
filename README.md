# Env Manager (working name)

A native Mac app for developers that keeps each project's env values and test logins in one place. Everything stays on your Mac: no server, no account.

## What it does

- Projects, each with environments such as production, staging and development
- Add a key once and it appears in every environment, with an empty value to fill in
- Paste a whole `.env` or drop the file in; the app splits it, suggests the environment and shows which saved values would change
- Marks and counts keys that have no value
- Copy or export an environment as a `.env` file
- Test logins per project and environment: email or username, password and role, each with one-click copy
- Updates itself from GitHub Releases, the same way Marquee does

## Where things are kept

- Env values, usernames and passwords: one item in your macOS Keychain
- Project, environment and key names, and the labels and roles of test logins: `~/Library/Application Support/Env Manager/projects.json`

The only network request is the update check to GitHub. It sends the app's version and nothing about your projects. You can turn it off in Settings.

## Status

Version 0.1.0 is built but not released. The first release needs a signing certificate; see [docs/RELEASING.md](docs/RELEASING.md).

## Website

`site/` is a single page, published to https://treposting.github.io/env-manager/ by the Website workflow on each push to `main`. It needs **Settings → Pages → Source** set to **GitHub Actions** once. Its DOWNLOAD row turns into a download link by itself after the first release.

To move it to a custom domain such as `env-manager.nahid.bd`: add a DNS `CNAME` record from that name to `treposting.github.io`, enter the domain under **Settings → Pages**, turn on **Enforce HTTPS**, and update the `og:image` address in `site/index.html`.

## Develop

Needs a Mac with Xcode 26.

- `make test` runs the tests
- `make run` builds and opens the app
- `make dmg` builds the universal DMG and the update zip
- `ENV_MANAGER_DEMO=values swift run EnvManager` opens it with made-up data kept in memory
