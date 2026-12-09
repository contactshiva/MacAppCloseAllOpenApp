<div align="center">

# 🪄 Mac Assistant
### Free, native Mac care — quit apps in one click, clean up space, keep your Mac healthy
*(formerly **CloseAll**)*

[![macOS](https://img.shields.io/badge/macOS-13.0%2B-blue?logo=apple&style=for-the-badge)](https://www.apple.com/macos/)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%20%2F%20M2%20%2F%20M3%20%2F%20M4-success?logo=apple&style=for-the-badge)](https://www.apple.com/mac/)
[![Swift](https://img.shields.io/badge/Swift-SwiftUI-orange?logo=swift&style=for-the-badge)](https://developer.apple.com/swift/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=for-the-badge)](LICENSE)
[![Free](https://img.shields.io/badge/Price-100%25%20Free%20%26%20Open%20Source-brightgreen?style=for-the-badge)](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases)
[![Official Website](https://img.shields.io/badge/Official%20Website-noteskart.com%2Fcloseall-indigo?style=for-the-badge&logo=safari)](https://noteskart.com/closeall.php)

[🌐 Product Page](https://noteskart.com/closeall.php) • [📥 Releases](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases) • [📖 Installation Guide](INSTALL.md) • [🗺️ Roadmap](docs/MAC_ASSISTANT_PLAN.md) • [Report Issue](https://github.com/contactshiva/MacAppCloseAllOpenApp/issues)

</div>

---

> **Status:** Mac Assistant 2.0 is in development. The latest published download is
> **CloseAll v1.0.0** on the [Releases page](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases).
> Build from source (below) to try Mac Assistant today.

## 🌟 What is Mac Assistant?

CloseAll started as a 1-click "Quit All Applications" utility. Mac Assistant keeps that and grows it into a free, native alternative to paid Mac cleaners — with a strong focus on **safety** (preview first, move to Trash, log everything) and on **developer junk** (Xcode, simulators, node_modules, Gradle, Docker…) that mainstream cleaners mostly miss.

## ✨ Features

### Available now
- **📊 Dashboard & Smart Scan** — one button checks junk, developer caches and startup items; live disk, memory, swap, Trash and uptime.
- **🗑️ System Junk** — user caches, logs, crash reports, old installers, old Downloads, Mail attachment copies, iOS firmware and backups, Trash. Caches and logs of running apps are never pre-selected.
- **🔨 Developer Cleanup** — Xcode DerivedData, Archives, Device Support, simulator caches and unavailable simulators; npm, Yarn, pnpm, Bun, pip, Gradle, CocoaPods, SwiftPM, Go, Cargo, Homebrew, Deno, pub and Maven caches; Docker prune; and stale `node_modules`, `build`, `.dart_tool`, `target`, `.build`, `.gradle`, `Pods`… in the project folders you choose.
- **🔍 Space Lens** — drill into any folder sorted by size, plus Spotlight-powered "Large Files" and "Large & Unused" lists.
- **📑 Duplicates** — finds files with identical content (size → partial hash → SHA-256), keeps the oldest copy, never lets you remove every copy, and ignores hard links.
- **📦 Uninstaller** — remove apps with their caches, preferences, containers, saved state and launch agents; "Reset App" without reinstalling; find leftovers of apps you already deleted.
- **🛠️ Maintenance** — Flush DNS, reindex Spotlight, rebuild the "Open With" menu, clear font caches, reset Quick Look, verify the startup disk, repair home permissions, thin Time Machine local snapshots, restart Dock / Finder / menu bar, purge memory — each with a plain "when you'd need it".
- **📈 Performance** — live CPU with history, memory pressure and swap, network speed, top processes by memory or CPU, battery health and cycle count (laptops), and **Keep Awake**.
- **✋ Privacy** — clear browser history and cookies (Chrome, Edge, Brave, Arc, Vivaldi, Opera, Safari, Firefox; only while the browser is closed), Recent Items, download history and the clipboard; see which apps can use your camera, microphone, screen and more.
- **🛡️ Security Checkup** — read-only status of FileVault, Firewall, SIP, Gatekeeper, automatic updates and XProtect, with links to fix each one, plus a pending-updates check.
- **📊 Menu bar** — optional CPU / memory next to the icon; the popover shows live stats and quick actions (Keep Awake, Flush DNS, Smart Scan, Performance).
- **⬆️ Updates** — on request, checks apps that update themselves (Sparkle feeds, stable channel only), Homebrew formulae and casks (update one or all), and App Store apps via `mas`.
- **🤖 Automation** — open at login (menu bar only), weekly read-only Smart Scan with a notification when 500 MB+ can be cleaned, low-disk warning, Quit-All profiles ("keep Xcode and Terminal open"), and `macassistant://` links for Shortcuts, Raycast and Alfred.
- **⏻ Startup Items** — your LaunchAgents with running state, enable/disable switches, and removal of agents whose program no longer exists; read-only view of system agents and daemons.
- **⚡️ Quit Apps** (the original CloseAll):
  - Quit all open apps with one click from the menu bar, the main window, the CLI or an optional ⌃⌥⌘Q shortcut.
  - Per-app memory and CPU (including helper processes), sort by usage, and **Quit Idle Apps** you haven't used for a while.
  - Protect apps with the shield; Finder is protected by default.
  - Graceful quit first (apps with unsaved documents can ask you), then SIGTERM / SIGKILL for stubborn apps.
  - **Reopen** everything you just closed.
- **🖥️ Menu bar popover** with the running-app list and quick actions.
- **🔐 Full Disk Access check** with a one-click link to System Settings.
- **📜 Activity Log** — every change Mac Assistant makes is recorded in `~/Library/Logs/MacAssistant/operations.log`.
- **⌨️ CLI** — `macassistant` (and the old `closeall` alias) for Terminal, Raycast, Alfred and Shortcuts.

### Coming next (see the [roadmap](docs/MAC_ASSISTANT_PLAN.md))
All planned phases are built (see the [plan](docs/MAC_ASSISTANT_PLAN.md)). Still to do for a public release: Developer ID signing and notarization, a new app icon, and the website page.

### How cleanup stays safe
- Nothing is removed until you review it; personal files (Downloads, backups, archives) are never pre-selected.
- Every removal passes `PathGuard`: only the exact folders a category owns, never system locations, `..` or symlink escapes.
- Files go to the **Trash** by default (Settings → Cleanup lets caches/logs/build folders skip the Trash).
- Every change is written to `~/Library/Logs/MacAssistant/operations.log`. Try `macassistant --scan` for a read-only report.

## 🛠️ Usage

### Main window & Dock
Open **Mac Assistant** from Applications, Spotlight or the Dock to show the main window.
Prefer the classic CloseAll behaviour (Dock click = quit everything)? Turn on
**Settings → General → Classic CloseAll mode**. Holding **Option** while clicking always opens the window.

### Menu bar
Click the ✨ wand icon for the running-apps list, **Quit All Apps**, **Reopen**, and a shortcut to the main window.

### Command line
```bash
macassistant              # Open the main window
macassistant --menubar    # Start quietly in the menu bar
macassistant --quit-now   # Quit all open applications and exit
macassistant -q --force   # Force quit all (unsaved work is lost)
macassistant --undo       # Reopen apps closed last time
macassistant --settings   # Open Settings
macassistant --scan       # Print what cleanup would find (read-only)
open "macassistant://quit-all?profile=Coding"   # Links: quit-all, undo, smart-scan, open/<section>,
                                                 # keep-awake?minutes=30, keep-awake?off, maintenance/<task>
macassistant --version    # Print the version
```

## 🧱 Build from source

Requirements: macOS 13+, Xcode 15+. `build.sh` makes a universal app (Apple silicon + Intel); `ARCH=arm64 ./scripts/build.sh` builds one architecture.
```bash
git clone https://github.com/contactshiva/MacAppCloseAllOpenApp.git
cd MacAppCloseAllOpenApp
swift test              # run the unit tests
./scripts/build.sh      # builds "Mac Assistant.app" (ad-hoc signed)
./scripts/install.sh    # copies it to /Applications and adds the CLI shortcuts
```
Upgrading from CloseAll? Your protected-apps list and preferences are imported automatically on first launch.

## 🛡️ Gatekeeper first-launch note
Mac Assistant isn't notarized yet, so macOS may say it's from an unidentified developer.
Right-click **Mac Assistant.app → Open → Open** (only needed once), or run:
```bash
xattr -cr "/Applications/Mac Assistant.app"
```

## ⚙️ Project structure
```
Package.swift                       # Swift package: app, core library, tests
Sources/
├── MacAssistant/                   # The app (AppKit lifecycle + SwiftUI)
│   ├── App/                        # AppDelegate (menu bar, Dock, CLI, URLs), main window, AutomationController
│   ├── Features/
│   │   ├── Dashboard/              # Live overview + Smart Scan
│   │   ├── Cleanup/                # Shared scan → review → clean screen (System Junk, Developer)
│   │   ├── SpaceLens/              # Folder sizes, large & unused files
│   │   ├── Uninstaller/            # Apps + leftovers, orphaned leftovers
│   │   ├── Startup/                # Launch agents & daemons
│   │   ├── Performance/            # Live stats, top processes, battery, Keep Awake
│   │   ├── Maintenance/            # Maintenance toolbox
│   │   ├── Privacy/                # Privacy cleanup + app permissions
│   │   ├── Security/               # Security Checkup
│   │   ├── Updates/                # App & Homebrew updates
│   │   ├── Duplicates/             # Duplicate finder
│   │   ├── QuitApps/               # Quit-all engine (AppManager), memory/CPU, idle apps, menu bar popover
│   │   └── Settings/               # Settings, protected apps, activity log, about
│   └── Shared/                     # Floating HUD, global hotkey
└── MacAssistantCore/               # UI-free, unit-tested logic
    ├── Cleanup/                    # CleanupRule protocol, System Junk + Developer rules, CleanupEngine
    ├── SpaceLens/                  # Folder measuring, Spotlight large-file search
    ├── Apps/                       # Installed apps, leftover & orphan finder
    ├── Startup/                    # LaunchAgent/Daemon parsing and launchctl control
    ├── Maintenance/                # Maintenance task catalogue and runner
    ├── Security/                   # Read-only security checks
    ├── Privacy/                    # Browser/recents/download-history rules, app permissions (TCC, read-only)
    ├── Updates/                    # Homebrew, Sparkle appcast and mas update checks, version compare
    ├── Duplicates/                 # Duplicate file finder
    ├── Automation/                 # macassistant:// commands, Quit-All profiles, alert policy
    ├── Settings/                   # SettingsManager + CloseAll → Mac Assistant migration
    ├── Safety/                     # PathGuard (delete allow-list), TrashService, OperationLog
    └── System/                     # ProcessRunner, PrivilegedRunner, SystemInfo, LiveStats, ProcessStats, Battery, KeepAwake, Permissions
Tests/MacAssistantCoreTests/        # XCTest suite
Resources/                          # Info.plist, app icon
Casks/                              # Homebrew casks (mac-assistant.rb, legacy closeall.rb)
scripts/                            # build.sh, install.sh, package.sh
docs/MAC_ASSISTANT_PLAN.md          # Research, feature plan and roadmap
```

## 🤝 Contributing
Bug reports, ideas and pull requests are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).
New cleanup categories must go through `PathGuard` and come with tests.

## 📄 License
Distributed under the **MIT License**. See [`LICENSE`](LICENSE).
