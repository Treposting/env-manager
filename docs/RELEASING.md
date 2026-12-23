# Releasing

Installed copies look at this repository's latest GitHub Release every hour, the same way Marquee does. When there's a newer version, the sidebar shows an update button and macOS shows a notification. The update is downloaded, checked and swapped in when the user chooses **Restart to Update**.

## Before the first release

1. **Releases must be public.** The app reads them without signing in, so while this repository is private it can't find any. Make the repository public, or publish releases to a separate public one and change `Updater.repository` and the workflow to match. Never put a GitHub token in the app.
2. **Create the signing certificate.** On your Mac, run:

   ```sh
   ./scripts/create-signing-cert.sh
   ```

   Add the three values it prints under **Settings → Secrets and variables → Actions**: `MACOS_SIGNING_IDENTITY`, `MACOS_SIGNING_CERT_PASSWORD` and `MACOS_SIGNING_CERT_P12`. Keep `env-manager-signing.p12` somewhere safe and never commit it.

Never change the certificate. An installed app only accepts updates signed with the same one, so a new certificate means everyone has to download the app again by hand.

## Each release

1. Move the notes in `CHANGELOG.md` under a heading like `## 0.2.0 — 2027-01-15` and merge to `main`.
2. Run **Actions → Release** with that version. Don't push tags by hand.

## The Keychain question after an update

The certificate is self-signed, so macOS treats each new build as a different app when it reads the Keychain. After an update it asks once for the Mac's login password; **Always Allow** keeps it quiet until the next update. All values are in one Keychain item so that it's one question, not one per value. Signing with an Apple Developer ID ($99 a year) would remove the question and the warning on first launch.
