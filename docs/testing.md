# Testing

## Unified Swift Test Suite

All Swift unit and integration tests live in `Tests/`:

- `Tests/SwitcherCoreTests/` — Shared core tests covering `AccountController`, `AccountStore` / credential sync, `SwitchService`, `CodexClientTransportTests` (process reuse, concurrency, idle expiry, timeouts, cancellation, credential replacement), `LiveSubscriptionTests` (JWT snapshots, HTTP transport validation, 401 inactive renewal & backoff, npm wrapper unwrapping), `AutoResetTests` and `WeeklyUsageNormalizerTests`.
- `Tests/CodexAccountSwitcherTests/` — macOS client tests covering `CodexClient`, `CodexExecutableLocator` (POSIX + `fish` login shells), `MenuBarPopover` / `ManageAccountsView` height bounds, `DesktopController`, `AppUpdater`, and `LaunchAtLoginState`.

Run the full Swift suite locally (supports both full Xcode and macOS Command Line Tools):

```bash
./scripts/run-tests.sh
```

`CodexClientTransportTests` compiles a temporary C fixture for local JSON-RPC checks.

## Release & Site Script Tests

```bash
node --test scripts/tests/*.test.mjs
```

## Native screenshots

Run the SwiftUI views against temporary profiles with demo data.

```sh
SWITCHER_POPOVER_CAPTURE_DIR="$PWD/.build/marketing" ./scripts/run-tests.sh --no-parallel --filter VisualDesignTests
```

The two READMEs use the light accounts and clients views and the dark Claude Code management view in English and Simplified Chinese. Review the generated images before replacing the corresponding files under `site/assets/`.
