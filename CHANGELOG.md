# Changelog

The Release workflow copies a version's section into its GitHub release, which the app shows before updating. Write it for the people using the app.

## 0.2.0 — 2026-12-23

### Added
- **Sync between your Macs.** Choose a folder in iCloud Drive, Dropbox or similar under Settings → Sync. Projects, values and test logins are saved there in one file, encrypted with your own password. If the same value was changed on two Macs, the app asks which one to keep.

## 0.1.1 — 2026-12-23

### Fixed
- The environment tabs no longer show the number of missing env values while you're looking at test logins.

## 0.1.0 — 2026-12-23

First version.

### Added
- **Projects and environments.** Add a key once and it appears in every environment, ready to fill in. Keys without a value are counted and marked.
- **Import.** Paste or drop a `.env`. The app suggests the environment and shows which saved values would change.
- **Export.** Copy an environment as `.env` text or save it as a file.
- **Test logins.** Keep the username, password and role of each test account, with one-click copy.
- **Updates.** The app checks for a new version and installs it when you choose to.
