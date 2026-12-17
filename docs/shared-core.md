# UniSwitch for macOS

## Boundaries

- `SwitcherCore` owns account models, `SwitcherVersion.current`, persisted settings, localization (`L10n`), registry/credential sync (`AccountStore`), Codex JSON-RPC (`CodexClient`), live subscription queries (`LiveSubscriptionClient`), pre-expiry reset consumption (`AutoReset`), and the ordered switch sequence (`SwitchService`).
- macOS (`Sources/CodexAccountSwitcher`) observes `AccountController` via `AppModel` (`onWillChange` for SwiftUI `ObservableObject` updates and `onSettledChange` for Sparkle install deferral).
- The client picker selects Codex by default. Claude Code, DeepSeek Harness and WorkBuddy each use their own saved configurations. Switching a configuration updates the selected client’s local settings.
