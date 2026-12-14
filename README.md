<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/account-switcher-logo-white.png">
    <img src="assets/account-switcher-logo.png" width="96" height="96" alt="Codex Account Switcher logo">
  </picture>
</p>

<h1 align="center">Codex Account Switcher</h1>

<p align="center">
  <strong>Manage Codex accounts and your own API providers in one native app.</strong><br>
  Browser logins, manual API configurations, usage tracking, and macOS local routing for Responses and Chat Completions.
</p>

<p align="center">
  <a href="https://github.com/amosnothing/codex-account-switcher/releases"><img alt="Release" src="https://img.shields.io/github/v/release/amosnothing/codex-account-switcher?sort=semver&label=release&color=2563eb"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-171513?logo=apple&logoColor=white">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple%20Silicon-arm64-171513">
  <img alt="Windows 10/11 x64" src="https://img.shields.io/badge/Windows-10%2F11%20x64-171513">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-171513"></a>
</p>

<p align="center">
  <a href="https://github.com/amosnothing/codex-account-switcher/releases"><b>Releases</b></a> ·
  <a href="#quick-start-with-a-manual-provider-macos"><b>API setup</b></a> ·
  <a href="#development"><b>Build from source</b></a>
</p>

<p align="center">
  English · <a href="README.zh-CN.md">中文</a>
</p>

![Native macOS Codex Account Switcher showing saved Codex profiles, usage, and account switching from the menu bar](assets/codex-account-switcher-hero.png)

<p align="center">Original project by <a href="https://liuzhao1225.github.io/codex-account-switcher/about/creator/">Zhao Liu (GitHub: liuzhao1225)</a> · <a href="https://x.com/liuzhao_666">X</a> · <a href="https://space.bilibili.com/1263732318">Bilibili</a></p>

**This project was forked from [liuzhao1225/codex-account-switcher](https://github.com/liuzhao1225/codex-account-switcher), originally created by Zhao Liu (liuzhao1225). [amosnothing](https://github.com/amosnothing/codex-account-switcher) independently develops and maintains this fork, adding custom API providers, local routing, and configuration management. Thanks to the original author for making the project open source. The current source version is `1.0.1`.**

Codex Account Switcher is a free, open-source native app for managing multiple authorized Codex accounts on macOS and Windows. Add personal, work, or client accounts through browser sign-in once, then switch accounts from the macOS menu bar or Windows system tray.

On macOS, adding or editing a manual configuration only saves it. Selecting a manual configuration applies it and restarts Codex Desktop. Automatic routing is enabled by default, while OpenAI session compatibility is off for new configurations; Responses configurations also support direct connections. Windows retains its close-and-reopen Desktop handoff. Saved credentials and profiles stay on your computer.

## What this fork adds in 1.0.0

- **Your own API providers:** save a name, API URL, key, and optional note alongside browser-login accounts. On macOS, edit existing configurations without deleting and recreating them.
- **Responses and Chat Completions routing on macOS:** connect Codex through a loopback-only router. Responses requests pass through; Chat Completions providers are adapted to Codex's request format, including streaming and tool calls.
- **Automatic model discovery:** fetch the upstream model list when selecting a manual configuration, preserve its order, synchronize Codex's model picker on macOS, and use the first model as the default. No manual model ID entry is needed in the Mac editor.
- **Continue existing OpenAI threads:** native Responses routes retain the `openai` provider identity, so compatible original threads can resume after the new connection configuration is loaded.
- **Save separately from applying:** editing never restarts Codex. Switching browser logins or selecting a manual configuration applies settings and restarts Codex. Selecting the current browser login again does not restart it. Quitting offers to restore a saved login and restart, quit only, or cancel.
- **A clearer Mac account list:** a solid avatar, a “Current account” badge, a stronger border, and a tinted background identify the selected account. The persistent recovery notice above the list has been removed.
- **Restore a saved Codex login:** return from a manual provider to previously saved browser credentials and configuration on macOS. Manual profiles remain saved for later use.
- **An independent update channel:** both clients and release scripts target this fork's repository rather than upstream. Publishing signed updates requires the setup described in [Platform releases](docs/platform-releases.md#fork-update-channel-100).

### Platform support

| Capability | macOS | Windows |
| --- | --- | --- |
| Browser-login accounts, usage, subscriptions, notes, and ordering | Supported | Supported |
| Add and validate manual API configurations | Supported | Supported; direct Responses-compatible provider |
| Edit an existing manual configuration | Full editor | Not exposed in the Windows UI |
| Local routing, Chat Completions conversion, and model-picker synchronization | Supported | Not implemented |
| Restart on manual selection, never on edits | Supported | Existing Desktop restart handoff |
| Strong selected-account styling described above | Supported | Existing Windows account list |

## Quick start with a manual provider (macOS)

1. Open **Manage Accounts → Add Manual Configuration**.
2. Enter a name, an API base URL or domain, and your API key; select **Responses** or **Chat Completions** to match the service.
3. Save. Switcher checks the authenticated model-list endpoint before saving; adding a configuration does not activate it.
4. Select the saved configuration in the account list and confirm. Switcher discovers its models and prepares local routing.
5. Switcher restarts Codex when selected. Keep Switcher running during automatic routing. Direct mode supports Responses only and bypasses the local router.

The provider must expose a compatible model-list endpoint. A successful model-list check does not verify generation permissions or available credit. API-key configurations do not show ChatGPT usage or subscription data. See the detailed sections below for editing, recovery, and protocol limitations.

## Download

Download the macOS ARM64 ZIP and SHA-256 checksum from this fork's [Releases page](https://github.com/amosnothing/codex-account-switcher/releases). Quit the previous Switcher before replacing the App. These manual builds are locally signed and not notarized; automatic updates are not enabled. Windows and Intel Mac packages are not provided. You can also build from source using the [development instructions](#development).

| Platform | Requirements | Download and install |
| --- | --- | --- |
| macOS | macOS 14+, Apple Silicon (arm64) | Download the ZIP from Releases, extract it and drag the app to Applications |
| Windows | Windows 10/11, x64 | Build locally; published EXE packages include the .NET and Swift runtimes |

## Features

| Feature | Details |
| --- | --- |
| **Browser sign-in & local registration** | Add new accounts via Codex's browser login flow or register the currently active `~/.codex/auth.json` login. |
| **Safe account handoff** | Atomically installs credentials and verifies the target identity, with rollback on failure. macOS restarts Desktop when switching browser logins or selecting a manual configuration; Windows retains its restart handoff. |
| **Usage & reset tracking** | Displays 7-day usage by default, optional exact 5-hour usage, selectable status-bar/tray percentage window, remaining banked reset counts, and configurable low-usage notifications. |
| **Live subscription dates** | Refreshes subscription validity, renewal, and delinquency details on both macOS and Windows, with inactive-account 401 token recovery and local caching. |
| **Use resets before expiry** | Opt-in automation that checks and consumes expiring `codexRateLimits` reset credits across saved accounts 10, 5, and 1 minute before expiry, backed by a bounded crash-resilient local log. |
| **Notes, ordering & localization** | Add custom account notes, reorder saved accounts in Manage Accounts, choose 3, 5, or 8 visible popover rows on macOS, and pick System Default, English, Simplified Chinese, or Italian. |

## Manual API configurations

On macOS, editing only saves settings; selecting applies them and restarts Codex. The current manual configuration can be selected again after editing. Confirmation warns that running tasks may be interrupted.

In **Manage Accounts → Add Manual Configuration**, enter a configuration name, API base URL/domain, and API key. Save, then select it in the account list to switch. Windows direct configurations require OpenAI Responses compatibility. On macOS, choose a Responses or Chat Completions upstream; automatic routing is the default, with direct mode available for Responses. OpenAI session compatibility is off by default for new configurations and applies only to Responses; enabling it keeps the built-in OpenAI provider identity. The Mac editor has no model picker or model ID field. Both connection modes discover upstream models on selection, synchronize the picker, and use the first as the default; legacy pinned models are ignored. Direct mode probes `/v1/responses` before switching and refuses to apply when the upstream only offers Chat Completions, with a prompt to use automatic routing instead. Bare domains use `https://domain/v1`; provide the full URL for other paths. OpenRouter domains are normalized to `https://openrouter.ai/api/v1` automatically, including when you paste `/v1` or the full `/api/v1/responses` URL. Explicit HTTP URLs are supported for local services.

Discovery uses Bearer authentication and the OpenAI-compatible `/v1/models` endpoint, appending `/models` when a version segment already exists. Candidate URLs follow cc-switch’s compatibility-path fallback order, trying another URL only on HTTP 404/405. Both `data[].id` and `models[].slug` / `id` responses are supported, with cancellation and a 15-second timeout per request. Discovered IDs retain upstream order and are deduplicated.

On Mac, the pencil action for a manual configuration opens the full editor for its name, URL, masked key, upstream format, and note. No deletion or recreation is needed; profile identity, creation time, and ordering are retained. All edits only update saved data. Select the configuration afterward to apply it and restart Codex. Stale editors cannot overwrite newer configurations, and failed saves roll back. Legacy profiles without a connection mode default to routing; explicitly direct profiles retain their mode. Exiting restores the previous Codex login or signed-out state, never a manual API direct connection.

Keys stay in private local `auth.json` files and never appear in account metadata or UI snapshots. Adding a configuration does not activate it. Before saving a new configuration and before each manual switch to it (including local routing), Switcher makes a fresh authenticated model-list request to check API connectivity and the authentication response. Failure, timeout, or cancellation prevents saving/switching and leaves Desktop open. This requires a model-list endpoint; it does not send a generation request or verify generation permissions or available credits. Switching updates both credentials and `config.toml`, temporarily overriding root provider, login method, credential storage, and default profile selectors while retaining other settings. Switching back restores the original configuration. API configurations do not poll ChatGPT usage/subscriptions or consume reset credits.

Direct configurations use private `manual-config-state.json`. macOS routing uses `routing-state.json` and `routing-model-catalog.json`. When `config.toml` is edited while an API configuration is active, normal switching retains unrelated settings, comments, and user model changes, restoring only the overlaid login selectors and removing the temporary provider. Switching also accepts an already removed temporary provider. Conflicting provider or login-selector edits still stop switching to protect those changes. The Codex login recovery feature below can back up and replace the damaged configuration. Unsupported complex provider syntax fails explicitly without replacing the existing configuration. Existing terminal sessions and explicit command-line/environment overrides retain Codex's normal precedence.

Deleting a configuration removes its local credentials directory, caches, and related recovery snapshots. Deleting an active manual configuration first switches to a saved Codex login and restarts Codex; without a saved login, deletion is blocked with a clear explanation.

## Continue an existing OpenAI thread (macOS Responses)

Manual **Responses** configurations with **Reuse OpenAI sessions** checked retain Codex's built-in `openai` provider identity and
connect to the local router through `openai_base_url`. Switching to a compatible API no
longer assigns a random `switcher_*` provider to the connection. Existing thread files
are neither rewritten nor copied.

1. Select **Responses** for a provider that supports the original thread's model, Responses inputs, and tool calls.
2. Activate the configuration. Switcher restarts Codex to load the connection settings.
3. Open the original OpenAI thread and continue chatting. Selection reloads the connection and model settings.

The router requests HTTP/SSE fallback when the built-in provider attempts a WebSocket
handshake, allowing Codex to send full conversation input. Messages, assistant replies,
and tool-call records are forwarded unchanged. This path was verified with Codex CLI
`0.165.0` and local fixtures, including resuming the same thread ID after changing endpoints
and checking its history. An already-running client may cache its old connection;
selecting a manual configuration restarts Codex, while saving edits does not.

Provider identity does not migrate upstream-owned state. Encrypted reasoning, compacted
context, and response IDs stored only on the previous service still require compatibility
at the new endpoint. History is never silently discarded to make a request succeed.
Chat Completions conversion keeps its separate provider; threads created under an older
`switcher_*` provider are not automatically rewritten. Older routing configurations migrate
while retaining their original credential and configuration restoration snapshots.

## Mac recovery to a Codex login

**Restore Codex Account** in **Manage Accounts** restores the browser credentials and configuration saved before entering a manual configuration or routing, without closing or restarting Desktop; restart Codex manually to load the restored configuration. Manual profiles remain saved. Switcher attempts automatic recovery when the active manual configuration is damaged, routing fails to start, or the current routed upstream returns 401 / 403. Direct requests cannot be monitored by Switcher; use the recovery button for their network errors.

Recovery requires a locally saved valid browser login. Expired or revoked credentials may still require login. Private `recovery-backup-*` directories retain files replaced during recovery; `official-account-recovery.json` contains the original login snapshot and credentials. Do not share them. Restart Codex Desktop manually after recovery, then start a new conversation; existing CLI sessions must also restart to load the restored configuration.

## Mac local routing

Manual configurations support Responses and Chat Completions upstreams. Select a configuration using automatic routing in the account list to start its local router. The editor has no model selection controls. Switcher installs a complete custom model catalog through `model_catalog_json`, preserving upstream IDs and order without mixing in bundled models. Supported requested models are forwarded; stale models from previous upstreams automatically use the current first-listed model. Selection restarts Codex Desktop to use the loopback-only (`127.0.0.1`) router; editing only saves changes. Upstream API keys remain in Switcher's private credentials; Codex receives a random local access credential.

Selecting a routed configuration applies its settings and restarts Desktop; existing CLI sessions must restart. Chat conversion temporarily disables Codex built-in web search and supports text, images, function/custom tools, JSON, and SSE. Unsupported Responses-only inputs, built-in tools, and server-side compaction fail explicitly. Native Responses is passed through. Continuation history is memory-only, bounded to 64 entries / 8 MiB; missing history requires resending the full conversation.

**Return to Direct** restores the original account and configuration. Keep Switcher running during routing. On exit, choose to restore a saved Codex login and restart, quit only, or cancel. Quit only restores baseline files and retains routing preference for the next launch; existing Codex clients must restart after exit to load the direct endpoint. Private `routing-state.json` includes original credentials: do not share it. External edits during active routing are protected; direct edits made while Switcher is closed become the next restoration baseline. After a forced exit, reopen Switcher to reconnect or return to direct mode.

This is a Codex-specific local router, with a 32 MiB request-body limit and up to eight concurrent connections. It does not expose LAN access or implement cc-switch's aggregation, multi-app routing, or automatic failover.

## Claude Code & Antigravity accounts

The menu-bar popover, Manage Accounts, and Settings all share a prominent client selector (**Codex / Claude Code / Antigravity**), so every tool always shows its own account list and its own settings section — Codex keeps its full feature set, the other tools get the same list/save/switch/delete treatment:

- **Save Current Login** parks the live login (Claude Code: Keychain `Claude Code-credentials` first, then `~/.claude/.credentials.json`, plus the `oauthAccount`/`userID` identity keys in `~/.claude.json`; Antigravity: Keychain `gemini`/`antigravity`, the `~/.gemini` token files, and editor `state.vscdb` rows). Switching back first parks the current login, then applies the selected one and rolls back on failure.
- **Claude Code** shares projects/settings/history across accounts — only credentials and identity keys change. Restart running `claude` sessions to pick up the new account.
- **Antigravity**: if the app is running it is quit before switching (save work first) and reopened afterwards (configurable in Antigravity settings). Saved bundles live under `tool-accounts/` in the app data directory with `0600` files; treat them like the tools' own credential files.
- **Unified settings page**: all three tools share the same global sections (General / Automation / Software Update); only the selected tool's own card is stacked on top, so switching tools never hides global settings.
- **Per-tool settings**: Claude Code settings control credentials-file mirroring, the config directory, and an optional manual API override (base URL / key / model ID, typeable by hand with optional model-list fetching) saved to the `env` block of `~/.claude/settings.json` (`ANTHROPIC_BASE_URL`/`ANTHROPIC_AUTH_TOKEN`/`ANTHROPIC_MODEL`; empty fields are removed). A hand-typed Codex model ID is preserved over the checked model list. Antigravity is Google OAuth only with no local endpoint/model setting, so manual models are unavailable there. Settings are persisted per tool and applied on the next switch.

## Privacy & Architecture

- Saved profiles live in `~/Library/Application Support/Codex Account Switcher/` on macOS (`0700` directories, `0600` files) and `%LOCALAPPDATA%\Codex Account Switcher\` on Windows (current-user ACLs).
- Every `codex app-server` session runs with file-backed credentials (`cli_auth_credentials_store="file"`) and disables background plugin/app sync (`features.plugins=false`, `features.remote_plugin=false`, `features.apps=false`, `features.shell_snapshot=false`) so profile folders stay lightweight.
- Idle quota sessions expire after 90 seconds, releasing child processes between 5-minute background polls while reusing warm sessions during active UI interactions.
- No developer-operated proxy, telemetry, or third-party forecast polling is included.

## Development

```bash
git clone https://github.com/amosnothing/codex-account-switcher.git
cd codex-account-switcher
./scripts/run-tests.sh
./scripts/package-local-app.sh
```

### Project layout

```text
Sources/CodexAccountSwitcher/   Native macOS SwiftUI menu-bar app and AppKit/Sparkle adapters
Sources/SwitcherCore/           Shared account store, controller, switching, RPC, subscription & auto-reset
Sources/SwitcherHost/           Typed single-pass JSON stdio host for the Windows client
Sources/SwitcherPlatform/       Win32 private ACLs, extended-path cleanup, and atomic writes
windows/                        Native Windows WPF/tray client, adapters, and UI/integration checks
Tests/                          Unified Swift Testing suite (core, transport, live subscriptions, macOS UI)
scripts/                        Test runner, local packaging, and release verification scripts
docs/                           Architecture, shared-core protocol, testing, and release documentation
```

## Documentation

- [Documentation index](docs/README.md)
- [System design](docs/system-design.md)
- [Shared core & Windows host](docs/shared-core.md)
- [Testing](docs/testing.md)
- [Platform releases](docs/platform-releases.md)

## License

Released under the [MIT License](LICENSE). Independent open-source project; not affiliated with or endorsed by OpenAI.
