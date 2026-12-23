# Env Manager (working name)

A native Mac app for developers that keeps each project's env values and test logins in one place. No server, no account: everything stays on your Mac unless you turn on encrypted sync.

## What it does

- Projects, each with environments such as production, staging and development
- Add a key once and it appears in every environment, with an empty value to fill in
- Paste a whole `.env` or drop the file in; the app splits it, suggests the environment and shows which saved values would change
- Marks and counts keys that have no value
- Copy or export an environment as a `.env` file
- Test logins per project and environment: email or username, password and role, each with one-click copy
- Keeps several Macs in step through a folder you choose, such as one in iCloud Drive or Dropbox
- Updates itself from GitHub Releases, the same way Marquee does

## Where things are kept

- Env values, usernames and passwords: one item in your macOS Keychain
- Project, environment and key names, and the labels and roles of test logins: `~/Library/Application Support/Env Manager/projects.json`

With sync on, everything above is also in `Env Manager Sync.envsync` in your chosen folder and in up to 30 earlier copies in `~/Library/Application Support/Env Manager/Sync`. All of them are encrypted with AES-256-GCM, using a key made from your password (PBKDF2-HMAC-SHA256, 600,000 rounds). The key is in the Keychain. The password isn't saved anywhere, so nobody can recover it.

The only network request is the update check to GitHub. It sends the app's version and nothing about your projects. You can turn it off in Settings.

## Download

Get the newest DMG from https://env-manager.nahid.bd or the [releases page](https://github.com/Treposting/env-manager/releases/latest). To publish a new version, see [docs/RELEASING.md](docs/RELEASING.md).

## Website

`site/` is a single page, published to https://env-manager.nahid.bd by the Website workflow on each push to `main`. Its Download button links straight to the newest release's DMG, so a release needs no change to the site.

The domain is a DNS `CNAME` record pointing to `treposting.github.io`, set under **Settings → Pages**. If it changes, update the full addresses at the top of `site/index.html`.

## Develop

Needs a Mac with Xcode 26.

- `make test` runs the tests
- `make run` builds and opens the app
- `make dmg` builds the universal DMG and the update zip
- `ENV_MANAGER_DEMO=values swift run EnvManager` opens it with made-up data kept in memory
