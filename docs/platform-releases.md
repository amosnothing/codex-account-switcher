# UniSwitch for Mac releases

## Manual macOS ZIP Release (no Apple membership required)

UniSwitch can be distributed as a locally signed, unnotarized ZIP.
`Release` signing/publication is opt-in: leave the repository Actions variable
`ENABLE_SIGNED_RELEASES` unset (or `false`) for manual releases. Set it to `true`
only after configuring every signing and notarization secret described below.

1. Commit the release sources and `.github/release-notes.md`, then push to `main`.
2. Run `./scripts/run-tests.sh --no-parallel` and `./scripts/package-local-app.sh`.
3. Archive the generated App with `ditto -c -k --sequesterRsrc --keepParent`.
   Generate a SHA-256 file from the ZIP directory, so it contains only the ZIP's
   filename rather than a machine-specific path.
4. In GitHub **Releases → Draft a new release**, create the matching version tag (for example `v1.1.0`) targeting the
   release commit on `main`, paste `.github/release-notes.md`, and attach
   `Codex-Account-Switcher-macos-arm64.zip` and its `.sha256` file.
5. Publish the release. Manual ZIP releases do not provide signed update feeds;
   users download and install them manually.

The App requires macOS 14+ on Apple Silicon. Explain that it is not notarized:
users should verify the download source and, if macOS blocks the first launch,
use **System Settings → Privacy & Security → Open Anyway**. Do not recommend
disabling Gatekeeper globally. Private keys, credentials and local `AGENTS.md`
must never be included in the archive or commit.

## Signed releases

Use one `v<major>.<minor>.<patch>` tag on main. Run `node scripts/validate-release-tag.mjs v1.1.0` with the intended tag to check `SwitcherVersion.current` in `Sources/SwitcherCore/Models.swift` and the fallback version in `scripts/package-local-app.sh`.

## Release Pipeline (`.github/workflows/release.yml`)

1. **`validate`** — Verifies tag format, commit ancestry on `main`, absence of an existing release for that tag, and script tests.
2. **`macos`** — Runs `./scripts/run-tests.sh`, packages `UniSwitch.app`, signs with Developer ID, notarizes and staples both the app and `Codex-Account-Switcher-macos-arm64.dmg`, generates `.sha256`, and signs `appcast.xml` for Sparkle.
3. **`publish`** — Verifies all artifacts and checksums via `scripts/verify-release-artifacts.mjs` and publishes one GitHub Release, triggering `.github/workflows/pages.yml` to update the hosted Sparkle `appcast.xml`.

## Sparkle updates

The feed at `https://amosnothing.github.io/uniswitcher-mac/updates/macos/appcast.xml` uses releases from `amosnothing/uniswitcher-mac`. Enable GitHub Pages with GitHub Actions for signed releases. ZIP-only releases do not create an appcast.

Before enabling automated releases, configure Developer ID signing and notarization credentials and the matching `SPARKLE_PRIVATE_KEY` secret. The inherited public key in `scripts/sparkle-public-key.txt` requires its corresponding private key. If you do not control it, distribute a manually verified build with your own public key first. Never commit private keys or disable signature verification.
