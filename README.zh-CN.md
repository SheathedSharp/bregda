<p align="center">
  <img src="assets/icon.png" alt="Bregda app icon" width="120" height="120" />
</p>

<h1 align="center">Bregda</h1>

<p align="center">
  为 macOS 打造的键盘优先默认浏览器切换器：原生液态玻璃浮窗，两段式直切 Chrome Profile。
</p>

<p align="center">
  <a href="https://github.com/SheathedSharp/bregda/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/SheathedSharp/bregda?display_name=tag&color=111218" /></a>
  <a href="https://github.com/SheathedSharp/bregda/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/SheathedSharp/bregda/actions/workflows/ci.yml/badge.svg" /></a>
  <img alt="Platform macOS 15+" src="https://img.shields.io/badge/macOS-15%2B%20(Liquid%20Glass%20on%2026%2B)-111218" />
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138" />
  <a href="LICENSE"><img alt="License MIT" src="https://img.shields.io/badge/license-MIT-2563EB" /></a>
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

---

*Bregda* 源自古诺尔斯语 *bregða*，意为「刹那闪现、瞬息移形」。

在 macOS 上同时使用 Safari 和多个 Google Chrome Profile（个人、工作、测试）时，在终端、Slack、邮件或编辑器里点一条链接，往往会随机撞进上次聚焦的那个窗口。

**Bregda** 注册为系统默认浏览器，平时静默藏在菜单栏，不占 Dock 图标。只有点击链接那一瞬，屏幕上方弹出一个像聚焦搜索（Spotlight）一样的液态玻璃小窗，顶部是可原生选择、编辑的 URL 栏（可点选任意片段，`⌘L` 编辑）。按 `⌘1` 打开 Safari，`⌘2` 用 Chrome 默认 Profile 打开，`⌘⇧2` 原地展开 Chrome Profiles 列表，选中后按 `Enter` 进入。也可随时用菜单栏或全局快捷键呼出选择器（默认 `⌃⌥B`，可在偏好设置中自定义）：在浏览器内呼出时会自动抓取当前活动标签页 URL 以便一键移形到其他浏览器或 Profile，在其他应用内则自动读取剪贴板链接（未编辑时也支持 `⌘V` 粘贴）。内置轻量 **Smart Routing** 偏好：支持浏览器/PWA 内点击链接自动回跳原浏览器、按来源应用或域名自动分流，并在屏幕顶部展开单色液态玻璃跃迁胶囊——按住 `⌥` 点击任意链接或点击胶囊上的 **Switch** 均可随时拦截改选。无需安装浏览器扩展。

## 界面预览

| 浏览器选择态（`⌘1` Safari / `⌘2` Chrome / `⌘⇧2` 切换 Profile） | Chrome Profiles 聚焦态（`⌘⇧2` 展开，`↑`/`↓` 或键入筛选，`Enter` 进入） |
|---|---|
| ![Bregda 暗色浏览态](assets/picker-browsers-dark.png) | ![Bregda Chrome Profiles 态](assets/picker-profiles-dark.png) |

| 亮色模式 | 首次读取 Chrome `Local State` 授权引导 |
|---|---|
| ![Bregda 亮色浏览态](assets/picker-browsers-light.png) | ![Bregda TCC 权限引导](assets/picker-permission-dark.png) |

## 设计取舍

- **`⌘ + 数字` 直达浏览器。** 按 `⌘1` 到 `⌘9` 立即打开对应浏览器；对 Chromium 系浏览器，默认走你钉选的 Profile 或当前活跃窗口。
- **`⌘⇧ + 数字` 两段式切 Profile。** 不把十几个 Profile 摊平成一长串杂乱列表；按 `⌘⇧2` 进入 Chrome Profiles 抽屉，支持直接敲字母按名称、邮箱或目录名（如 `Profile 1`）实时筛选，按 `Enter` 打开。
- **行内编辑 URL。** 顶部为原生 AppKit 文本框，可点选、拖拽选中任意片段而不拖动浮窗；`⌘L` 聚焦并全选；未编辑时 `⌘V` 从剪贴板粘贴有效 URL。
- **中文输入法下快捷键不失效。** `KeyEventTranslator` 按物理 ANSI 与小键盘 `keyCode` 映射 `⌘` 数字组合，哪怕当前处于中文拼音输入法，`⌘1`、`⌘2`、`⌘⇧2`、`⌘C`、`⌘D` 同样直接响应。
- **原生液态玻璃与 Portal Morph 形态变形动效。** 在 macOS 26 及以上系统动态挂载原生 `NSGlassEffectView`（macOS 15 自动回退到 `NSVisualEffectView`），且可在 macOS 15、26、27 任意版本 CLT 下零报错编译。选定浏览器或 Profile 时在第 0 帧零延迟启动目标浏览器，同时整个玻璃浮窗流畅变形收束为单色跃迁胶囊（展示目标图标、域名、错位滑动的 Bregda 标与 1pt 光学玻璃轮廓流光），短暂停顿后轻盈上浮融入目标窗口；自动直达时在菜单栏下方如 Dynamic Island 般展开单色胶囊（悬停暂停、点击 **Switch** 拦截改选，结束时折回收顶）。可在 **偏好设置 → Motion** 切换 `Expressive` / `Subtle` / `Off` 并现场预览，自动遵循系统「减弱动态效果」。
- **智能路由与浏览器标签页接管。** 在 **偏好设置 → Routing** 中，可设置浏览器或 Chrome/Safari Web App 内点击链接时自动回跳原浏览器、预选其他浏览器或始终弹窗；支持按来源应用与域名配置优先规则（含 `Always Show Picker` 例外）；任意链接按住 `⌥ Option` 点击可临时强制弹窗；支持在 Safari、Chrome、Arc、Brave、Edge、Vivaldi、Orion 内用 `⌃⌥B` 直接抓取当前标签页 URL，也提供一键复制的 `bregda://` 书签脚本兼容任意浏览器。
- **可选应用内与浏览器链接点击拦截。** 微信、企业微信、QQ 以及 Chrome / Safari 等应用默认会在自身内置 WebView 或当前浏览器内直接消费链接点击，不会经过系统默认浏览器。在 **偏好设置 → Intercept**（或菜单栏 **Intercept In-App Links**，默认关闭，开启后通过原生 macOS 辅助功能权限生效）中可按需启用：任意应用内按住 `⌥ Option + 点击`（可自定义）即可将链接交由 Bregda 选浏览器/Profile；对微信、企业微信、QQ 等内置浏览器应用可直接拦截普通左键链接（并可选接管公众号/分享卡片弹出的内置浏览器窗口且自动关闭原窗）；在 Chrome / Safari 内也可选仅拦截命中跨浏览器/Profile 路由规则或跨站点外链的点击。地址栏、搜索框与聊天输入框永不拦截。
- **干净的浏览器发现。** `BrowserDiscovery` 自动排除 Bregda 自身、其他路由工具（如 Velja、Finicky）、Playwright 缓存里的 `Google Chrome for Testing.app` 以及顺手声明了 `https` 的非浏览器应用（如需显示可在偏好设置中手动开启）。
- **Zoom 会议。** 安装 Zoom 后，可在 **偏好设置 → General → Other URL Handlers** 中启用标有 **matching links only** 的 Zoom 应用。打开 `zoom.us` 或其子域名上的 HTTPS `/j/<会议 ID>` 链接时，可在选择器中选择该应用。Bregda 查找注册了 `zoommtg` 或 `zoomus` 的应用，两种协议均可用时优先使用 `zoommtg`。带有注册令牌的链接通过浏览器打开。
- **Telegram 聊天与消息。** 在 **偏好设置 → General → Other URL Handlers** 中启用注册了 `tg` 协议的客户端。打开 `t.me`、`telegram.me` 或 `telegram.dog` 上指向公开用户名、频道、消息或话题的 HTTPS 链接时，即可在选择器中选择该客户端。也支持以 `/c/` 开头的私有频道和群组消息链接。登录、代理、邀请及机器人操作链接仍通过浏览器打开。

## 安装与使用

系统要求：macOS 15 及以上（macOS 26 及以上启用原生 `NSGlassEffectView` 液态玻璃），Apple Silicon（`arm64`）。

### 方式一：Homebrew（推荐）

```bash
brew install --cask sheathedsharp/tap/bregda
open /Applications/Bregda.app
```

后续升级运行 `brew upgrade --cask bregda`。

### 方式二：直接下载预编译版本

1. 前往 [GitHub Releases](https://github.com/SheathedSharp/bregda/releases/latest) 下载最新的 `Bregda-*-macOS-arm64.zip`。
2. 解压后将 `Bregda.app` 拖入 `/Applications`。
3. 开源预编译包采用本地 ad-hoc 签名，未购买 Apple 开发者公证，首次运行前在终端清除隔离属性即可：

   ```bash
   xattr -cr /Applications/Bregda.app
   open /Applications/Bregda.app
   ```

### 方式三：源码构建（无需安装 Xcode）

仅需 macOS Command Line Tools（Swift 6，`xcode-select --install`）：

```bash
git clone https://github.com/SheathedSharp/bregda.git
cd bregda
./Scripts/test.sh
./Scripts/build-app.sh --install
open /Applications/Bregda.app
```

### 首次配置

1. 点击菜单栏右上角的 Bregda 标志，选择 **Set Bregda as Default Browser**（或在 **系统设置 > 桌面与程序坞 > 默认网页浏览器** 中选择 **Bregda**）。
2. 点开任意链接后按 `⌘⇧2`（或打开偏好设置），点击一次 **Grant Access** 确认目录授权，即可读取本机 Chrome 的 `Local State`。

## 快捷键一览

全局 **打开选择器**（在任意应用内呼出 Bregda：位于浏览器内时优先读取当前活动标签页 URL，否则读取剪贴板或进入 URL 输入）：默认 `⌃⌥B`，可在 **偏好设置 → General** 自定义录制。点击任意外部链接时按住 **`⌥ Option`** 可临时跳过自动路由规则、强制打开选择器。

### 浏览器列表

| 按键 | 行为 |
|---|---|
| `⌘1` - `⌘9` | 在对应浏览器中打开链接（Chromium 使用默认 Profile） |
| `⌘⇧1` - `⌘⇧9` | 进入对应浏览器的 Profile 列表 |
| `⌘L` | 编辑 URL（聚焦顶栏并全选） |
| `⌘V` | 从剪贴板粘贴 URL |
| `↑` / `↓`、`j` / `k`、`Ctrl+P` / `Ctrl+N` | 上下移动选中项 |
| `→` 或 `Tab` | 进入当前选中浏览器的 Profile 列表 |
| `Enter` | 用当前选中的浏览器打开 |
| `⌘C` | 复制链接并关闭浮窗 |
| `⌘T` | 切换清理追踪参数（`utm_*`、`fbclid`、`gclid`、`spm`、`vd_source`、`si`、`igshid`） |
| `⌘,` | 打开偏好设置 |
| `Esc` | 关闭浮窗并将焦点交回原应用 |

### URL 编辑态（顶栏输入框聚焦）

| 按键 | 行为 |
|---|---|
| `⌘1` - `⌘9` | 打开浏览器（会先提交有效 URL） |
| `⌘⇧1` - `⌘⇧9` | 打开对应浏览器的 Profile 列表 |
| `↵`、`↓` 或 `Tab` | 完成编辑（提交） |
| `Esc` | 取消编辑（恢复上次有效 URL；若为空打开则关闭浮窗） |
| `⌘A` / `⌘C` / `⌘V` / `⌘X` / `⌘Z` | AppKit 原生文本编辑 |

### Profile 列表

| 按键 | 行为 |
|---|---|
| `↑` / `↓`、`Ctrl+P` / `Ctrl+N` | 上下选择 Profile |
| `1` - `9` | 筛选框为空时直接选中第 1 到第 9 个 Profile |
| 任意字符 | 按展示名、账号邮箱或目录名实时筛选 |
| `Enter` | 使用当前选中的 Profile 打开链接 |
| `⌘D` | 将当前 Profile 设为该浏览器的默认 Profile（供 `⌘1`–`⌘9` 直接打开） |
| `⌘⇧2`（同浏览器） | 循环切换下一个 Profile |
| `Esc`、`←` 或空筛选时 `Backspace` | 返回浏览器列表 |

## 两个关键的 macOS 底层处理

1. **Chrome 已运行时切 Profile 失效问题。** Chrome 运行时，通过标准 `NSWorkspace.open(_:withApplicationAt:)` 传入 `--profile-directory` 会被系统直接丢弃。`BrowserLaunchPlan` 会判断目标浏览器是否已在运行：已运行时直接调用 bundle 内可执行文件传入 `["--profile-directory=<dir>", url]`，走 Chromium `ProcessSingleton` IPC 精准落入目标 Profile 且不产生多余 Dock 弹跳；未运行时改走 `NSWorkspace.openApplication(at:configuration:)` 由 LaunchServices 托管进程生命周期。
2. **macOS 对 Chrome 数据目录的 `com.apple.macl` 保护。** 新版 macOS 拦截未授权进程读取 `~/Library/Application Support/Google/Chrome/Local State`。`ProfileRepository` 显式识别 `EPERM`，在面板里给出预定位目录的一键 **Grant Access** 按钮并持久化书签，不会静默展示空列表。

支持 Profile 切换的 Chromium 浏览器包括 Google Chrome、Chrome Canary、Chrome Beta、Arc、Brave、Microsoft Edge、Vivaldi、Opera、Chromium 与 Dia。

## 开源协议

采用宽松的 [MIT License](LICENSE)，允许自由使用、修改、分发及二次开发。
