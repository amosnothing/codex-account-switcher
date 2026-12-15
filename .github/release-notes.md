# UniSwitch v1.1.0 — 多客户端配置 / Multi-client configurations

## 中文

- macOS 版启动时默认显示 Codex。点击客户端名称可搜索和切换客户端，在设置中最多可固定三个常用客户端。
- Claude Code、DeepSeek Harness 和 WorkBuddy 支持保存多套 API 配置。在「管理账号」中添加或编辑，保存后点击「切换」应用。
- Claude Code 保留登录账号切换功能。切换配置后请新建会话。DeepSeek Harness 必要时需重启，WorkBuddy 已有会话可能需要重新选择模型。
- 更新应用和客户端图标。移除 Antigravity 入口，保留本地账号档案。

### macOS 手动安装

适用于 macOS 14 及以上版本的 Apple Silicon Mac。请核对下载来源与校验值。退出旧版后解压并运行 UniSwitch.app。若本地签名且未经公证的版本被拦截，请在确认来源可信后前往「系统设置 → 隐私与安全性 → 仍要打开」。

## English

- UniSwitch for macOS starts on Codex. Search the client menu and pin up to three clients in Settings.
- Save multiple API configurations for Claude Code, DeepSeek Harness and WorkBuddy. Add or edit a configuration in Manage Accounts, then click Switch to apply it.
- Claude Code still supports saved logins. Start a new session after switching. DeepSeek Harness may need a restart, and existing WorkBuddy chats may require selecting the model again.
- Updated the app and client icons. Removed Antigravity from navigation and preserved its local account archives.

### Manual installation on macOS

Requires macOS 14 or later on Apple Silicon. Verify the download source and checksum. Quit the previous version, extract the archive and open UniSwitch.app. If macOS blocks a locally signed, unnotarized build, confirm that you trust its source before choosing System Settings → Privacy & Security → Open Anyway.

```bash
shasum -a 256 -c Codex-Account-Switcher-macos-arm64.zip.sha256
```
