# MomentQuota · 此刻提醒器

A native macOS menu bar monitor for Codex and Antigravity quotas, with a floating desktop panel and a focus timer. Built with SwiftUI and AppKit.

Click the timer in the menu bar to check remaining quotas. In **Settings → Language**, select **System**, **English** or **简体中文**. The default follows macOS, using English for other languages. In **Time zone**, choose **Local Time** (default), UTC, or a region and city. Reset times and update times use the same zone and your regional clock format. Changes apply immediately and do not affect countdowns.

单击菜单栏的计时器图标，就能查看 Codex、Antigravity Gemini 和 Claude / GPT 的 **5 小时与每周剩余额度**。菜单按所选时区显示预计重置时间，桌面面板还会显示倒计时。具体模型组和周期以本机客户端返回值为准。

- 在「窗口设置 → 语言」选择跟随系统、English 或简体中文。默认跟随 macOS，非中文系统使用英文。
- 在「时区」选择本地时间、UTC 或地区下的城市。预计重置及更新时间按所选时区和系统地区格式显示，切换后立即生效，不改变倒计时。
- 每 5 分钟自动刷新，也可以从菜单手动刷新。收起浮窗后继续更新。
- 浮窗支持置顶、透明度和大小调整。宽度达到 660 点时，两个服务并排显示。
- 可选专注计时器，支持自定义提醒、暂停、恢复和系统通知。

## Features

- See Codex and Antigravity quota percentages and reset countdowns in your menu bar or floating panel.
- Quotas refresh every five minutes; you can also refresh manually.
- Adjustable floating window size and opacity, with an optional always-on-top setting.
- Optional focus timer with pause, resume, sound and notification settings.

## Build & install · 构建与运行

**Requirements:** Apple Silicon Mac, macOS 13 or later, Xcode Command Line Tools (Swift compiler and macOS SDK), and Python 3. No external Swift packages are required.

**[Download MomentQuota v1.5.0](https://github.com/askxiaozhang/MomentQuota/releases/tag/v1.5.0)** — the ZIP includes a ready-built Apple Silicon application, ad-hoc signed and not notarized by Apple. Extract the ZIP, move `MomentQuota.app` to Applications, and open it. You can also build locally using the commands below.

**[下载安装包 v1.5.0](https://github.com/askxiaozhang/MomentQuota/releases/tag/v1.5.0)**（Apple Silicon，未经 Apple 公证），也可按下文自行编译。

需要 Apple Silicon Mac、macOS 13 或更高版本、含 Swift 编译器和 macOS SDK 的 Xcode 命令行工具、Python 3。无需第三方 Swift 依赖。

```sh
git clone https://github.com/askxiaozhang/MomentQuota.git
cd MomentQuota
bash build.sh
open build
```

Move the generated `build/MomentQuota.app` to Applications and open it. The build is ad-hoc signed locally and is not notarized by Apple. On first launch the app attempts to register a login item, which you can manage in System Settings → General → Login Items & Extensions.

将生成的「MomentQuota.app」移到「应用程序」后打开。构建脚本使用本机临时签名，应用未经 Apple 公证。首次启动会尝试注册登录项，可在系统设置的「通用 → 登录项与扩展」中管理。

## Data sources & privacy · 数据来源与隐私

| Service | Quota source | If unavailable |
| --- | --- | --- |
| Codex | Local `codex app-server`, using `account/rateLimits/read` | Sign in to the Codex CLI; choose its executable in Settings if needed. |
| Antigravity | Local daemon, queried through the loopback interface | Open and sign in to Antigravity, then refresh. Client updates may affect compatibility. |

Quota checks do not start model conversations. MomentQuota uses the signed-in local clients and does not require a separate API key or `.env` file. The clients themselves may use the network to retrieve account data. App preferences and timer state are stored locally. Do not share account information, local paths, daemon files or access tokens in issue reports.

| 服务 | 读取方式 | 无数据时 |
| --- | --- | --- |
| Codex | 启动本机 `codex app-server`，调用 `account/rateLimits/read` | 确认 CLI 已登录，必要时在设置里选择可执行文件 |
| Antigravity | 从 `~/.gemini/antigravity/daemon/hub_*.json` 获取本机端口和临时令牌，通过回环地址查询 `RetrieveUserQuotaSummary` | 打开并登录 Antigravity 后刷新。客户端版本变化可能影响接口 |

额度查询不会发起模型对话。应用不要求填写 API Key，不需要 `.env`，不把本机令牌写入日志。客户端本身可能联网获取账户数据。窗口偏好、提醒文字与计时状态由 macOS 保存在本机。没有重置时间时显示“暂未提供重置时间”。

提交问题时请遮盖账户信息、额度截图和本机路径，不要上传客户端配置、守护进程文件或访问令牌。

## Tests · 测试

Run the following local checks using simulated data:

```sh
mkdir -p build
xcrun swiftc -swift-version 5 Sources/Core.swift Tests/main.swift -o build/checks
./build/checks
```

The default tests cover quota parsing, reset-time conversion, menu text, timer behavior and timeouts. The optional `./build/checks --live` additionally queries the local Codex account.

默认使用模拟数据，覆盖额度解析、重置日期换算、菜单文案、计时和超时处理。可选的 `./build/checks --live` 会额外查询本机 Codex 账户。

## License

[MIT](LICENSE). Independent community project, unaffiliated with OpenAI or Google.
