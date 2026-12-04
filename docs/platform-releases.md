# Platform Releases

## Manual macOS ZIP Release (no Apple membership required)

The first fork build can be distributed as a locally signed, unnotarized ZIP.
`Release` signing/publication is opt-in: leave the repository Actions variable
`ENABLE_SIGNED_RELEASES` unset (or `false`) for manual releases. Set it to `true`
only after configuring every signing and notarization secret described below.

1. Commit the release sources and `.github/release-notes.md`, then push to `main`.
2. Run `./scripts/run-tests.sh --no-parallel` and `./scripts/package-local-app.sh`.
3. Archive the generated App with `ditto -c -k --sequesterRsrc --keepParent`.
   Generate a SHA-256 file from the ZIP directory, so it contains only the ZIP's
   filename rather than a machine-specific path.
4. In GitHub **Releases → Draft a new release**, create the matching version tag (for example `v1.0.1`) targeting the
   release commit on `main`, paste `.github/release-notes.md`, and attach
   `Codex-Account-Switcher-macos-arm64.zip` and its `.sha256` file.
5. Publish the release. Manual ZIP releases do not provide signed update feeds;
   users download and install them manually. Do not advertise Windows binaries
   or automatic updates for a macOS-only ZIP release.

The App requires macOS 14+ on Apple Silicon. Explain that it is not notarized:
users should verify the download source and, if macOS blocks the first launch,
use **System Settings → Privacy & Security → Open Anyway**. Do not recommend
disabling Gatekeeper globally. Private keys, credentials and local `AGENTS.md`
must never be included in the archive or commit.

## Unified Version Sources

macOS and Windows publish together from a single `v<major>.<minor>.<patch>` tag on `main`. Before building, `scripts/validate-release-tag.mjs` checks that all three build version definitions match the tag:

1. `Sources/SwitcherCore/Models.swift` (`SwitcherVersion.current`)
2. `scripts/package-local-app.sh` (`APP_VERSION=${RELEASE_VERSION:-...}`)
3. `windows/Directory.Build.props` (`<Version>...</Version>`)

## Release Pipeline (`.github/workflows/release.yml`)

1. **`validate`** — Verifies tag format, commit ancestry on `main`, absence of an existing release for that tag, and script tests.
2. **`macos`** — Runs `./scripts/run-tests.sh`, packages `Codex Account Switcher.app`, signs with Developer ID, notarizes and staples both the app and `Codex-Account-Switcher-macos-arm64.dmg`, generates `.sha256`, and signs `appcast.xml` for Sparkle.
3. **`windows`** — Runs Windows process-tree checks, shared-core Swift tests, host integration checks, WPF UI checks, builds self-contained `Codex-Account-Switcher-windows-x64.exe` with embedded `SwiftRuntime.zip`, and verifies `--self-test`.
4. **`publish`** — Verifies all artifacts and checksums via `scripts/verify-release-artifacts.mjs` and publishes one GitHub Release, triggering `.github/workflows/pages.yml` to update the hosted Sparkle `appcast.xml`.

## Fork update channel (1.0.0)

The maintained repository is `amosnothing/codex-account-switcher`. Build versions are
`1.0.1`. Both clients use this repository's GitHub Pages feeds:

- macOS: `https://amosnothing.github.io/codex-account-switcher/updates/macos/appcast.xml`
- Windows: `https://amosnothing.github.io/codex-account-switcher/updates/windows/latest.json`

Feed preparation reads only this repository's Releases. Asset validation accepts
only download and release-note URLs belonging to this repository. Changing Git's
remote alone does not change any of these application update settings.

Before publishing an update, enable GitHub Pages with GitHub Actions, merge the
release commit into `main`, and configure the release workflow's signing secrets.
The public verification keys were inherited from upstream; their corresponding
private keys are not included in the repository. If those private keys are not
yours, generate your own signing keys and replace `scripts/sparkle-public-key.txt`,
`scripts/windows-update-public-key.txt`, and `WindowsUpdater.PublicKeySpkiBase64`
before distributing the first build. Configure matching `SPARKLE_PRIVATE_KEY` and
`WINDOWS_UPDATE_PRIVATE_KEY` repository secrets, as well as the macOS signing and
notarization credentials required by `release.yml`. Never commit private keys or
disable signature verification. Pushing a branch does not publish a release or
make the feeds available; the release workflow publishes from a matching `v*` tag.
