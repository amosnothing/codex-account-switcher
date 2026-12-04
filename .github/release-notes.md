# v1.0.1 — 恢复账号切换自动重启 / Restore Automatic Restart on Account Switch

## 中文

- 修复 macOS 普通 Codex 登录账号之间切换后不自动重启的问题：先关闭 Codex，再替换并校验凭证，最后重新打开。
- 重复选择当前普通账号不会重启；手动 API 配置的选择和编辑行为保持不变。
- 新增回归测试覆盖重启顺序、关闭失败、重开失败，以及当前账号和无效账号不重启。

### 安装与升级

适用于 **macOS 14+、Apple Silicon（M 系列）**。下载 `Codex-Account-Switcher-macos-arm64.zip`，解压后先退出旧版 Switcher，再将 App 替换到“应用程序”。从 1.0.0 升级请手动下载，此版本不启用自动更新。切换账号会重启 Codex，可能中断正在运行的任务。

此包为本地签名、未经 Apple 公证的版本。确认来源可信后，如首次启动被拦截，请前往“系统设置 → 隐私与安全性 → 仍要打开”。仅提供 macOS ARM64 包，不提供 Windows 或 Intel Mac 包。

下载 ZIP 和同名 `.sha256` 后，在文件所在目录运行：

```bash
shasum -a 256 -c Codex-Account-Switcher-macos-arm64.zip.sha256
```

### 验证

Swift 测试套件（核心 185 项、macOS 104 项）通过；3 项需要真实安装环境的集成测试按条件跳过。17 项发布脚本测试及版本一致性校验通过。未执行真实账号切换的 GUI 手动验证。

## English

- Restore automatic Codex restart when switching between browser-login accounts on macOS: close Codex, replace and verify credentials, then reopen it.
- Selecting the current browser-login account again does not restart Codex. Manual API selection and editing behavior is unchanged.
- Add regression coverage for restart ordering, close/reopen failures, and current or unknown account selections.

For **macOS 14+ on Apple Silicon**. Download and extract the ZIP, quit the previous Switcher, and replace the App in Applications. Upgrading from 1.0.0 requires a manual download; automatic updates are not enabled. Account switching may interrupt running Codex tasks.

This build is locally signed and not notarized by Apple. If macOS blocks the first launch, verify the source and use **System Settings → Privacy & Security → Open Anyway**. No Windows or Intel Mac package is provided. Verify the ZIP with the accompanying SHA-256 file using the command above.

Validation: the Swift suites (185 core tests and 104 macOS tests) passed; three opt-in installed-environment integrations were skipped. All 17 release-script tests and version consistency validation passed. A manual GUI switch with real accounts was not performed.
