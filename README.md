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
- **📊 Dashboard** — disk space, memory and swap, open apps, Trash size, and uptime, refreshed live.
- **⚡️ Quit Apps** (the original CloseAll):
  - Quit all open apps with one click from the menu bar, the main window or the CLI.
  - Protect apps with the shield; Finder is protected by default.
  - Graceful quit first (apps with unsaved documents can ask you), then SIGTERM / SIGKILL for stubborn apps.
  - **Reopen** everything you just closed.
- **🖥️ Menu bar popover** with the running-app list and quick actions.
- **🔐 Full Disk Access check** with a one-click link to System Settings.
- **📜 Activity Log** — every change Mac Assistant makes is recorded in `~/Library/Logs/MacAssistant/operations.log`.
- **⌨️ CLI** — `macassistant` (and the old `closeall` alias) for Terminal, Raycast, Alfred and Shortcuts.

### Coming next (see the [roadmap](docs/MAC_ASSISTANT_PLAN.md))
| v2.0 — Clean up | v2.1 — Care | v2.2 — Automate |
| :--- | :--- | :--- |
| System Junk · Developer Cleanup · Space Lens disk map · App Uninstaller with leftovers · Startup Items | Maintenance toolbox (DNS, Spotlight, LaunchServices…) · Menu bar stats · Battery health · Keep Awake · Privacy · Security Checkup | App updates · Scheduled scans & low-disk alerts · Shortcuts actions · Duplicate finder |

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
macassistant --version    # Print the version
```

## 🧱 Build from source

Requirements: macOS 13+, Xcode 15+ (or the Swift toolchain).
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
│   ├── App/                        # AppDelegate (menu bar, Dock, CLI flags), main window + sidebar
│   ├── Features/
│   │   ├── Dashboard/              # Live system overview
│   │   ├── QuitApps/               # Quit-all engine (AppManager), menu bar popover, window view
│   │   └── Settings/               # Settings, protected apps, activity log, about
│   └── Shared/                     # Floating HUD
└── MacAssistantCore/               # UI-free, unit-tested logic
    ├── Settings/                   # SettingsManager + CloseAll → Mac Assistant migration
    ├── Safety/                     # PathGuard (delete allow-list), TrashService, OperationLog
    └── System/                     # ProcessRunner, PrivilegedRunner, SystemInfo, Permissions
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
