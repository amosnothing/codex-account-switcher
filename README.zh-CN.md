<p align="center"><img src="site/assets/uniswitch.png" width="100" alt="UniSwitch"></p>

<h1 align="center">UniSwitch for Mac</h1>

<p align="center"><strong>在 Mac 菜单栏切换 Codex 账号，随时查看剩余额度。</strong><br>
免费开源 · macOS 14 及以上 · Apple Silicon</p>

<p align="center">
  <a href="https://github.com/amosnothing/uniswitcher-mac/releases/download/v1.1.0/Codex-Account-Switcher-macos-arm64.zip"><strong>下载 Mac 版 ↓</strong></a> ·
  <a href="https://github.com/amosnothing/uniswitcher-mac/releases/latest">更新说明</a> ·
  <a href="README.md">English</a>
</p>

白天用团队账号写代码，晚上切回个人项目。点开 UniSwitch，就能看清当前用的是哪个 Codex 账号、5 小时和 7 天额度各剩多少、什么时候重置。常用的 API 地址、密钥和模型也可以分组保存，切换时无需反复修改配置文件。

<p align="center">
  <img src="site/assets/accounts-zh.png" width="43%" alt="Codex 多账号列表、剩余额度、重置时间和当前 API 配置">
  <img src="site/assets/claude-zh.png" width="43%" alt="在 Claude Code 中切换个人和工作 API 配置">
</p>
<p align="center"><em>Mac 原生界面实拍，使用演示数据，分别展示浅色和深色模式。</em></p>

## 一个菜单，管理四个客户端

<img align="right" src="site/assets/clients-zh.png" width="32%" alt="搜索和固定常用客户端">

- **Codex** 默认打开。切换已保存的 ChatGPT 登录账号，查看可用额度，或选择自己的 API 服务和模型。
- **Claude Code** 可保存当前登录，也可切换多套 API 配置。切换后新建会话即可使用。
- **DeepSeek Harness** 可切换桌面端默认配置。如果仍显示旧模型，请重启客户端。
- **WorkBuddy** 可切换自定义模型。已有会话可能需要重新选择模型。

点击客户端名称即可搜索，在「设置」中最多可固定三个常用客户端。

<br clear="right">

## 第一次使用

1. 下载 [Mac 安装包和校验文件](https://github.com/amosnothing/uniswitcher-mac/releases/tag/v1.1.0)。在下载目录运行 `shasum -a 256 -c Codex-Account-Switcher-macos-arm64.zip.sha256`，确认结果为 `OK`。
2. 退出旧版，解压并打开 **UniSwitch.app**。当前版本采用本地签名，未经 Apple 公证。如果 macOS 拦截，请先确认下载来源可信，再前往「系统设置 → 隐私与安全性 → 仍要打开」。
3. 点开菜单栏图标，选择客户端，进入「管理账号」。支持登录的客户端可以保存账号，也可以选择手动添加配置，填写服务地址、API 密钥和模型。
4. 先保存手头的工作，再点击「切换」并确认当前配置。切换时可能会关闭并重新打开 Codex 桌面端。

## 免费范围

UniSwitch 是免费的 Codex 多账号切换和额度查看工具。你需要使用自己的账号或 API 密钥。服务商决定账号权限、用量上限和费用，UniSwitch 不提供 ChatGPT 订阅或 API 赠送额度。

## 本地数据与网络请求

账号档案保存在本机，包含敏感凭据。请保护好 Mac 用户账号，反馈问题时隐去邮箱、密钥和日志中的个人信息。登录和额度查询会访问相关服务。开启 Codex 本地路由后，请求会经由本机回环地址转发给你选择的服务商，请只使用可信地址。

[查看存储与切换机制](docs/system-design.md) · [贡献代码](https://github.com/amosnothing/uniswitcher-mac/pulls)

## 本地开发

在 macOS 上使用 Swift 6.2 或更高版本，在项目根目录执行以下命令。

```sh
./scripts/run-tests.sh --no-parallel
node --test scripts/tests/*.test.mjs
./scripts/package-local-app.sh
```

构建产物位于 `.build/out/Products/Release/UniSwitch.app`。测试和发布步骤见[开发文档](docs/README.md)。

## 项目源流

UniSwitch for Mac 由 [amosnothing](https://github.com/amosnothing) 维护，最初从刘朝（Zhao Liu）的 [liuzhao1225/codex-account-switcher](https://github.com/liuzhao1225/codex-account-switcher) 分叉而来。原作者的版权声明保留在 [MIT 许可证](LICENSE) 中。
