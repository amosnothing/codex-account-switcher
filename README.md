<p align="center"><img src="site/assets/uniswitch.png" width="100" alt="UniSwitch"></p>

<h1 align="center">UniSwitch for Mac</h1>

<p align="center"><strong>Switch Codex accounts and check remaining usage from the Mac menu bar.</strong><br>
Free and open source · macOS 14+ · Apple Silicon</p>

<p align="center">
  <a href="https://github.com/amosnothing/uniswitcher-mac/releases/download/v1.1.0/Codex-Account-Switcher-macos-arm64.zip"><strong>Download for Mac ↓</strong></a> ·
  <a href="https://github.com/amosnothing/uniswitcher-mac/releases/latest">Release notes</a> ·
  <a href="README.zh-CN.md">简体中文</a>
</p>

Working on a personal project after a day on your team account? Open UniSwitch to see which Codex login is active, compare the five-hour and weekly limits, then select the account you want. Save API profiles for all four clients so you can change providers without editing configuration files by hand.

<p align="center">
  <img src="site/assets/accounts.png" width="43%" alt="Codex accounts with five-hour and weekly usage and a selected API profile">
  <img src="site/assets/claude.png" width="43%" alt="Switching between personal and work API profiles in Claude Code">
</p>
<p align="center"><em>Native Mac views with sample accounts. Light and dark appearances.</em></p>

## Four clients in one menu

<img align="right" src="site/assets/clients.png" width="32%" alt="Search and pin Codex, Claude Code, DeepSeek Harness and WorkBuddy">

- **Codex** opens by default. Switch saved ChatGPT logins, check remaining usage where available, or select an API endpoint and model.
- **Claude Code** lets you save the current login or switch API profiles. Start a new session after switching.
- **DeepSeek Harness** lets you change the desktop default. Restart the client if it still shows the old model.
- **WorkBuddy** lets you switch custom models. In an existing conversation, you may need to select the model again.

Click the client name to search. Pin up to three favorites in Settings for quick access.

<br clear="right">

## Get started

1. Download the [Mac ZIP and checksum](https://github.com/amosnothing/uniswitcher-mac/releases/tag/v1.1.0). In the download folder, run `shasum -a 256 -c Codex-Account-Switcher-macos-arm64.zip.sha256` and check for `OK`.
2. Quit any previous version, unzip the download and open **UniSwitch.app**. The current build is locally signed and unnotarized. If macOS blocks it, verify the source before choosing **System Settings → Privacy & Security → Open Anyway**.
3. Open the menu bar icon, choose a client and select **Manage Accounts**. Save a login where supported or choose **Add Manual Configuration** and enter your provider's URL, key and model.
4. Save work first. Choose **Switch** and check the active profile. Switching can close and reopen Codex Desktop.

## What’s free?

UniSwitch is a free Codex account switcher and usage tracker. Bring your own accounts and API keys. Your provider controls access, usage limits and billing. UniSwitch does not issue ChatGPT subscriptions or API credits.

## Local data and API routing

Saved profiles contain sensitive credentials. Keep your Mac user account private and exclude credentials, logs and personal details from bug reports. Login and usage checks contact the relevant services. When you enable optional local routing for Codex, requests pass through a loopback address to your selected provider. Use only endpoints you trust.

[Storage and switching details](docs/system-design.md) · [Contribute a fix](https://github.com/amosnothing/uniswitcher-mac/pulls)

## Development

Use Swift 6.2 or later on macOS. From the repository root, run

```sh
./scripts/run-tests.sh --no-parallel
node --test scripts/tests/*.test.mjs
./scripts/package-local-app.sh
```

The build produces `.build/out/Products/Release/UniSwitch.app`. See the [developer guide](docs/README.md) for testing and release instructions.

## Project history

UniSwitch for Mac is maintained by [amosnothing](https://github.com/amosnothing). It started as a fork of [liuzhao1225/codex-account-switcher](https://github.com/liuzhao1225/codex-account-switcher) by Zhao Liu (刘朝). The original copyright notice is preserved in the [MIT License](LICENSE).
