<p align="center">
  <img src="assets/icon.png" alt="Bregda app icon" width="120" height="120" />
</p>

<h1 align="center">Bregda</h1>

<p align="center">
  A keyboard-first macOS default browser picker with native Liquid Glass UI and two-stage Chrome profile switching.
</p>

<p align="center">
  <a href="https://github.com/SheathedSharp/bregda/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/SheathedSharp/bregda?display_name=tag&color=111218" /></a>
  <a href="https://github.com/SheathedSharp/bregda/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/SheathedSharp/bregda/actions/workflows/ci.yml/badge.svg" /></a>
  <img alt="Platform macOS 15+" src="https://img.shields.io/badge/macOS-15%2B%20(Liquid%20Glass%20on%2026%2B)-111218" />
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138" />
  <a href="LICENSE"><img alt="License MIT" src="https://img.shields.io/badge/license-MIT-2563EB" /></a>
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
</p>

---

*Bregda* comes from Old Norse *bregða*: to flash in a blink, to shift form or path in an instant.

When you click a link in Slack, Terminal, Mail, or an editor on macOS, the link lands in whichever browser window happened to be focused last. If you keep Safari for personal reading and several Google Chrome profiles for work, staging, and side projects, every external link becomes guesswork.

**Bregda** registers as your default browser and stays invisible in the menu bar until a URL arrives. A Spotlight-sized glass panel opens under your cursor with a native editable URL bar (click or drag to select any substring, `⌘L` to edit). Press `⌘1` for Safari, `⌘2` for Chrome's default profile, or `⌘⇧2` to step into Chrome's profiles, pick one, and press `Enter`. Open the picker anytime from the menu bar or global shortcut (default `⌃⌥B`, customizable in **Preferences**): if you are in a browser, Bregda reads the active tab URL directly so you can move the page across browsers or profiles in one keystroke; otherwise it reads your clipboard (`⌘V` also pastes when the URL bar is not focused). Optional lightweight **Smart Routing** preferences automatically return links clicked inside browsers or Web Apps back to their host browser (or match simple source-app/domain rules), accompanied by a floating Dynamic-Island-style monochrome Liquid Glass capsule — hold `⌥` on any link click or click **Switch** on the capsule to pick another destination anytime. No browser extensions to install, and no Dock icon.

## Interface

| Browsers (`⌘1` Safari, `⌘2` Chrome, `⌘⇧2` Profiles) | Chrome profiles (`⌘⇧2`, then `↑`/`↓` or type to filter, then `Enter`) |
|---|---|
| ![Bregda browser picker in dark mode](assets/picker-browsers-dark.png) | ![Bregda Chrome profiles view in dark mode](assets/picker-profiles-dark.png) |

| Light mode | First-run macOS TCC profile grant |
|---|---|
| ![Bregda browser picker in light mode](assets/picker-browsers-light.png) | ![Bregda Chrome Local State permission prompt](assets/picker-permission-dark.png) |

## Design principles

- **Command-digit to open.** Press `⌘1` through `⌘9` to open the URL immediately in that browser. For Chromium browsers, the shortcut uses your pinned default profile or the browser's active profile.
- **Command-Shift-digit for profiles.** Press `⌘⇧2` to expand Chrome's profile list in place. Type any characters to filter by display name, email, or directory (`Profile 1`), then press `Enter`.
- **Inline URL editing.** The header URL is a native AppKit field: select and tweak hosts or paths without dragging the panel; `⌘L` focuses and selects all; `⌘V` pastes a detected URL when not editing.
- **IME-safe shortcuts.** `KeyEventTranslator` maps digits and Command shortcuts by physical ANSI and numpad keycodes, so `⌘1`, `⌘2`, and `⌘⇧2` still fire when a Chinese or Japanese input method is active.
- **Native Liquid Glass & Portal Morph motion.** `SpotlightGlassPanel` hosts SwiftUI inside `NSGlassEffectView` on macOS 26+ (falling back to `NSVisualEffectView` on macOS 15). Choosing a destination launches the target browser on frame 0 with zero delay while the panel smoothly morphs into a sculpted monochrome departure capsule with Bregda's shifting mark and a crisp optical glass rim trace, then lifts gracefully away. Auto-routed links unfurl a non-activating Dynamic-Island-style capsule below the menu bar with hover-to-pause and a one-click **Switch** button. Motion style (`Expressive`, `Subtle`, `Off`) is configurable under **Preferences → Motion** and automatically honors macOS Reduce Motion.
- **Smart Routing & browser tab handoff.** Under **Preferences → Routing**, choose whether links clicked inside browsers or Chrome/Safari Web Apps auto-return to that browser, pre-select another browser, or always open the picker; add optional source-app/domain rules (including `Always Ask` exceptions); hold `⌥ Option` while clicking any link to bypass rules; and grab the active tab from Safari, Chrome, Arc, Brave, Edge, Vivaldi, or Orion via `⌃⌥B` (or from any browser via the `bregda://` bookmarklet).
- **Opt-in in-app & browser link click interception.** Apps like WeChat, WeCom, QQ, and web browsers (Chrome, Safari, Arc) normally consume link clicks internally without invoking macOS's default browser. Under **Preferences → Intercept** (or via the menu bar **Intercept In-App Links** toggle, off by default and backed by standard macOS Accessibility permission), Bregda can intercept links before they open internally: hold `⌥ Option` (customizable) while clicking any URL in any app to choose a browser/profile; intercept direct left-clicks (and rich share-card WebView windows, optionally auto-closing them) in built-in browser apps like WeChat/WeCom/QQ; and optionally intercept clicks inside Chrome/Safari when they match a cross-browser/profile Routing rule or jump to an external site. Editable inputs (address bars, search fields, compose boxes) are never intercepted.
- **Noise-free browser discovery.** `BrowserDiscovery` filters out Bregda itself, other pickers such as Velja or Finicky, Playwright's `Google Chrome for Testing.app`, and non-browser apps that register `https` (you can still enable those under **Preferences**).
- **Zoom meetings.** With Zoom installed, enable the Zoom app marked **matching links only** under **Preferences → General → Other URL Handlers**. The picker offers the enabled app for HTTPS `/j/<meeting ID>` links on `zoom.us` and its subdomains. Bregda looks up apps registered for `zoommtg` or `zoomus`, preferring `zoommtg` when an app supports both. Links with a registration token use the browser flow.
- **Telegram chats and messages.** Enable a client registered for `tg` under **Preferences → General → Other URL Handlers**. The picker offers it for HTTPS links to public usernames, channels, messages and threads on `t.me`, `telegram.me` and `telegram.dog`, including private message links under `/c/`. Login, proxy, invite and bot action links stay in the browser.

## Install

Requirements: macOS 15 or newer (macOS 26 or newer for `NSGlassEffectView`), Apple Silicon (`arm64`).

### Option 1: Homebrew (recommended)

```bash
brew install --cask sheathedsharp/tap/bregda
open /Applications/Bregda.app
```

Upgrade later with `brew upgrade --cask bregda`.

### Option 2: Download a release binary

1. Download the latest `Bregda-*-macOS-arm64.zip` from [GitHub Releases](https://github.com/SheathedSharp/bregda/releases/latest).
2. Unzip and drag `Bregda.app` into `/Applications`.
3. Because release builds are ad-hoc signed rather than notarized with a paid Apple Developer ID, clear the quarantine attribute once before the first launch:

   ```bash
   xattr -cr /Applications/Bregda.app
   open /Applications/Bregda.app
   ```

### Option 3: Build from source (no Xcode required)

Requires Swift 6 Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/SheathedSharp/bregda.git
cd bregda
./Scripts/test.sh
./Scripts/build-app.sh --install
open /Applications/Bregda.app
```

### First-time setup

1. Click the Bregda mark in the menu bar and select **Set Bregda as Default Browser** (or pick **Bregda** under **System Settings > Desktop & Dock > Default web browser**).
2. Press `⌘⇧2` on any link (or open **Preferences**) and confirm **Grant Access** once so macOS allows Bregda to read Chrome's `Local State`.

## Keyboard shortcuts

Global **Open Picker** (summons Bregda from any app — reads the frontmost browser's active tab URL when enabled, otherwise falls back to the clipboard or editable input): default `⌃⌥B`, customizable under **Preferences → General**. Hold **`⌥ Option`** while clicking any external link to bypass Smart Routing rules and force the picker.

### Browser list

| Key | Action |
|---|---|
| `⌘1` to `⌘9` | Open the link in that browser (uses the default profile for Chromium browsers) |
| `⌘⇧1` to `⌘⇧9` | Open that browser's profile list |
| `⌘L` | Edit URL (focus header field, select all) |
| `⌘V` | Paste URL from clipboard into the picker |
| `↑` / `↓`, `j` / `k`, `Ctrl+P` / `Ctrl+N` | Move the browser selection |
| `→` or `Tab` | Open the selected browser's profile list |
| `Enter` | Open the link in the selected browser |
| `⌘C` | Copy the URL and close |
| `⌘T` | Toggle tracking parameter stripping (`utm_*`, `fbclid`, `gclid`, `spm`, `vd_source`, `si`, `igshid`) |
| `⌘,` | Open Preferences |
| `Esc` | Dismiss Bregda and return focus to the previous app |

### URL editing (header field focused)

| Key | Action |
|---|---|
| `⌘1` to `⌘9` | Open in browser (commits valid URL first) |
| `⌘⇧1` to `⌘⇧9` | Open profiles for that browser |
| `↵`, `↓`, or `Tab` | Done editing (commit) |
| `Esc` | Cancel edit (restore last valid URL, or dismiss if opened empty) |
| `⌘A` / `⌘C` / `⌘V` / `⌘X` / `⌘Z` | Native text editing via AppKit |

### Profile list

| Key | Action |
|---|---|
| `↑` / `↓`, `Ctrl+P` / `Ctrl+N` | Move the profile selection |
| `1` to `9` | Select profile 1 through 9 when the filter is empty |
| Any character | Filter profiles by display name, account email, or directory name |
| `Enter` | Open the link in the selected profile |
| `⌘D` | Pin the selected profile as that browser's default for `⌘1`–`⌘9` launches |
| `⌘⇧2` (same browser) | Cycle to the next profile |
| `Esc`, `←`, or `Backspace` (empty filter) | Return to the browser list |

## How Chrome profile switching works

Two macOS details break naive browser pickers, and Bregda handles both explicitly:

1. **Already-running Chrome ignores `NSWorkspace` arguments.** When Chrome is already running, passing `--profile-directory` through standard `NSWorkspace.open(_:withApplicationAt:)` drops the flag and reuses the last active window. `BrowserLaunchPlan` checks whether the browser is running. If it is, `BrowserLauncher` runs the bundle's executable directly with `["--profile-directory=<dir>", url]` so Chromium's `ProcessSingleton` IPC routes the URL to the exact profile without bouncing a second Dock icon. If the browser is not running, `BrowserLauncher` starts it through `NSWorkspace.openApplication(at:configuration:)` so LaunchServices owns the process.
2. **macOS protects Chrome's `Local State` directory.** Modern macOS applies `com.apple.macl` protection to `~/Library/Application Support/Google/Chrome`. Rather than failing silently with an empty list, `ProfileRepository` detects `EPERM` and shows a single **Grant Access** action pre-navigated to Chrome's data directory. Once confirmed, Bregda stores a bookmark and reads profiles directly on future launches.

Supported Chromium profile browsers include Google Chrome, Chrome Canary, Chrome Beta, Arc, Brave, Microsoft Edge, Vivaldi, Opera, Chromium, and Dia.

## Project layout

```text
.
├── Package.swift
├── Resources/
│   └── Info.plist              # http/https/file/html URL and document handler registration
├── Scripts/
│   ├── build-app.sh            # Release or debug build, codesign, lsregister, optional --install
│   ├── generate-icon.swift     # Pure CoreGraphics Swiss-grid icon and 10-size .icns generator
│   └── test.sh                 # Swift Testing runner compatible with CLT-only macOS
├── Sources/
│   ├── BregdaCore/             # Pure domain logic (discovery, Local State parser, launch plan, reducer)
│   └── BregdaApp/              # AppKit NSPanel + NSGlassEffectView host, key translator, SwiftUI HUD
├── Tests/
│   └── BregdaCoreTests/        # 33 Swift Testing unit tests across 6 suites
└── assets/
    ├── logo.svg                # Pure vector Bregda brand mark
    ├── icon.png                # 512x512 rendered macOS app icon
    ├── social-preview.png      # 1280x640 OpenGraph card
    └── picker-*.png            # Rendered interface previews
```

## License

MIT. Free to use, modify, redistribute, or build upon with no commercial restrictions. See [LICENSE](LICENSE).
