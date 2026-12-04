# v1.0.0 — 自定义 API 配置与本地路由 / Custom API Configurations & Local Routing

## 中文

此版本为本 Fork 的 macOS 手动下载安装包，适用于 **macOS 14 及以上、Apple Silicon（M 系列）**。

### 新增与修复

- **自定义 API 配置**：保存并编辑配置名、域名、密钥、接口格式和备注；保留账号顺序与身份，无需删除重建。
- **自动路由与直连**：默认自动路由，支持 Responses 和 Chat Completions 上游；Responses 也可选择直连。
- **自动同步模型**：选择配置时重新获取上游模型列表，同步到 Codex，并以首个模型为默认值，无需手填模型 ID。
- **兼容 OpenAI 历史会话**：默认开启，适用于 Responses；上游仍需支持原会话的模型、协议及工具调用。Chat Completions 使用独立 Provider。
- **编辑与应用分开**：添加、编辑只保存，不重启 Codex；选择配置时校验并应用设置，然后重新打开 Codex。当前配置编辑后也可再次选择。
- **切回 Codex 登录**：手动配置出现问题时，可切回已保存的 Codex 登录账号；从手动配置切回时会重启 Codex。
- **退出提醒**：使用手动配置时退出，可选择“切回登录账号并重启”“仅退出”或“取消”。自动路由依赖 Switcher 运行，仅退出后当前模型可能无法使用。
- **删除清理**：删除配置同时移除本地凭证、缓存和相关恢复备份；删除当前手动配置前，先切回已保存的登录账号。
- **账号去重与兼容性**：阻止重复导入同一账号，保留同邮箱的不同工作区，并修复历史账号迁移兼容问题。

### 下载与安装

1. 下载 `Codex-Account-Switcher-macos-arm64.zip`，解压后将 App 拖入“应用程序”。
2. 先退出旧版 Switcher，再打开新版。
3. **此包为本地签名、未经 Apple 公证的版本**。确认下载来源可信后，如果首次打开被 macOS 拦截，前往“系统设置 → 隐私与安全性 → 仍要打开”。无需全局关闭系统安全检查。
4. 可下载同名 `.sha256` 文件，在两个文件所在目录执行：

   ```bash
   shasum -a 256 -c Codex-Account-Switcher-macos-arm64.zip.sha256
   ```

### 使用须知

- 切换配置会重启 Codex，可能中断运行中的任务，请先保存或结束任务。
- 自动路由期间保持 Switcher 运行；直连仅支持 Responses。
- 恢复登录或删除当前手动配置前，需已有可用的 Codex 浏览器登录账号。
- API 服务需提供兼容的模型列表接口。列表校验不代表生成权限或余额已验证。
- 此次仅提供 macOS ARM64 安装包；**不提供 Windows/Intel Mac 包，也不启用自动更新**。

### 验证

- Swift 完整回归：核心 185 项、macOS 103 项通过。
- 原生界面覆盖中、英、意三种语言及明暗主题；应用包与本地签名已校验。
- 3 项需真实安装环境的集成测试按条件跳过；未使用用户 API 密钥执行真实生成请求。

## English

This fork release provides a manually installed macOS build for **macOS 14+ on Apple Silicon**.

### Changes

- Add and edit API names, URLs, keys, upstream formats, notes, connection modes and session compatibility without recreating profiles.
- Automatic routing is the default and supports Responses and Chat Completions. Responses also supports direct connections.
- Fetch and synchronize upstream models on selection, preserving their order and using the first as the default.
- OpenAI session compatibility is enabled by default for Responses. The upstream must support the original model, protocol and tools. Chat Completions uses a separate provider.
- Saving edits does not apply changes or restart Codex. Selecting a configuration validates it, closes the old client, applies settings and reopens Codex. Edited active profiles can be selected again.
- Return from a broken manual connection to a saved Codex browser login. Returning from a manual profile restarts Codex.
- On quit, choose to restore a saved login and restart Codex, quit only, or cancel. Quitting stops the local router and may make the current models unavailable.
- Deletion removes local credentials, caches and related recovery snapshots. Active manual profiles first return to a saved login.
- Reject duplicate account imports while preserving distinct workspaces sharing an email; retain legacy account migration compatibility.

### Installation and limitations

1. Download `Codex-Account-Switcher-macos-arm64.zip`, extract it and move the App into Applications.
2. Quit the previous Switcher before opening the new build.
3. **This build is locally signed and not notarized by Apple.** If macOS blocks the first launch, verify the source and use **System Settings → Privacy & Security → Open Anyway**. Do not disable system-wide security checks.
4. Verify the ZIP with its accompanying `.sha256` file using the command above.

Switching may interrupt running Codex tasks. Keep Switcher open while routing. A saved browser login is required to restore it or delete an active manual profile. Model-list validation does not verify generation permissions or credit. **This release contains no Windows or Intel Mac package and does not enable automatic updates.**

Validation: 185 core tests and 103 macOS tests passed; native layouts were rendered in three languages and both appearances. Three opt-in real-environment integrations were skipped. No live generation request was made with the user's API key.
