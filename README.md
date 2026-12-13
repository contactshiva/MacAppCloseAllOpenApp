<div align="center">

# ⚡️ CloseAll for macOS
### The 1-Click "Quit All Applications" Utility for Mac

[![macOS](https://img.shields.io/badge/macOS-13.0%2B-blue?logo=apple&style=for-the-badge)](https://www.apple.com/macos/)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%20%2F%20M2%20%2F%20M3%20%2F%20M4-success?logo=apple&style=for-the-badge)](https://www.apple.com/mac/)
[![Swift](https://img.shields.io/badge/Swift-6.0-orange?logo=swift&style=for-the-badge)](https://developer.apple.com/swift/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=for-the-badge)](LICENSE)
[![Free](https://img.shields.io/badge/Price-100%25%20Free%20%26%20Open%20Source-brightgreen?style=for-the-badge)](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases)
[![Official Website](https://img.shields.io/badge/Official%20Website-noteskart.com%2Fcloseall-indigo?style=for-the-badge&logo=safari)](https://noteskart.com/closeall.php)

<p align="center">
  <b>Tired of right-clicking every open app in your macOS Dock to select "Quit"?</b><br>
  CloseAll gives you a native, blazing-fast single click to close all running applications at once.
</p>

[🌐 Official Product Page](https://noteskart.com/closeall.php) • [📥 Download .DMG](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/latest/download/CloseAll.dmg) • [📦 Download .PKG](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/latest/download/CloseAll.pkg) • [📖 Installation Guide](INSTALL.md) • [Report Issue](https://github.com/contactshiva/MacAppCloseAllOpenApp/issues)

---

</div>

## 🌟 Why CloseAll?

On macOS, quitting multiple applications is slow and tedious:
- You have to right-click each individual icon in your Dock and select **Quit**.
- Or cycle through apps with `Cmd + Tab` and press `Cmd + Q` dozens of times.
- AppleScript solutions are sluggish and often hang on dialogs.

**CloseAll solves this with a single click.** Place it in your Dock or Menu Bar — clicking it immediately terminates all eligible user applications in milliseconds, plays a gentle audio confirmation, and displays a sleek floating HUD.

---

## 🚀 Instant Download & Installation

| Package | Format | Best For | Direct Link |
| :--- | :--- | :--- | :--- |
| **CloseAll Disk Image** | `.dmg` | **Most Users (Drag to Applications)** | [**Download CloseAll.dmg**](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/latest/download/CloseAll.dmg) |
| **CloseAll Installer** | `.pkg` | **System Admins & Automated Installs** | [**Download CloseAll.pkg**](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/latest/download/CloseAll.pkg) |
| **Portable Archive** | `.zip` | **Direct File Extraction** | [**Download CloseAll-v1.0.1.zip**](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/latest/download/CloseAll-v1.0.1.zip) |

*(For Homebrew instructions and source compilation, see [INSTALL.md](INSTALL.md)).*

---

## ✨ Features

- **⚡️ 1-Click Dock Execution**:
  - Keep `CloseAll.app` in your macOS Dock.
  - **1 Click**: Instantly quits all open applications with audio and floating HUD confirmation.
  - **Option + Click**: Opens the Preferences & Whitelist manager.
- **🖥️ Menu Bar Utility**:
  - Sits in your top menu bar with a live count of active apps.
  - Interactive popover shows running processes with real icons and PIDs.
  - Click **Quit All Apps**, toggle **Force Quit**, or exclude specific apps.
- **🛡️ Smart System Protection**:
  - **Finder Protected**: Finder is excluded by default so your desktop and wallpaper never glitch.
  - **System Daemons Protected**: Strictly targets `.regular` user apps. Never touches Control Center, WindowManager, Dock, or macOS services.
- **🔒 Flexible Whitelisting**:
  - Click the **Shield** next to any app in the menu bar to protect it from being quit.
  - Whitelist custom bundle IDs in Preferences.
- **💾 Safe Document Handling & Multi-Stage Termination**:
  - Sends standard Cocoa `terminate()` first to allow applications with unsaved changes to prompt.
  - Dynamically polls for exit every 100ms.
  - Apps that are still open are left alone, so a "Save changes?" box is never cut off.
  - Force quitting apps that do not close is optional and off by default. Turn it on in Preferences only if you accept losing unsaved work.
- **↩️ 1-Click Undo / Reopen**:
  - Accidental click? Hit **Reopen** (or run `closeall --undo`) to immediately restore all apps closed in the last session.
- **⌨️ Terminal & Scripting CLI**:
  - Integrates seamlessly with Raycast, Alfred, Automator, and Terminal via the `closeall` CLI tool.
- **🪶 Zero Dependencies & Native**:
  - 100% pure Swift 6 and SwiftUI. No Electron, no Python, no Node.js, no bloat.

---

## 🎯 Comparison: CloseAll vs. Alternatives

| Feature | CloseAll | Right-Click Dock | Cmd+Q Cycle | Activity Monitor |
| :--- | :---: | :---: | :---: | :---: |
| **1-Click Execution** | **Yes (1 Click)** | No (2 clicks per app) | No (manual cycle) | No |
| **Time to Close 10 Apps** | **< 200 ms** | ~30 seconds | ~15 seconds | ~45 seconds |
| **Visual HUD Feedback** | **Yes** | No | No | No |
| **Undo / Reopen Apps** | **Yes** | No | No | No |
| **App Whitelist / Exclusions** | **Yes** | No | No | No |
| **Finder & System Safe** | **Yes** | Manual | Manual | Risky |
| **Menu Bar Resident** | **Yes** | No | No | No |

---

## 🛠️ Usage Modes

### 1. Dock Mode (Recommended)
Drag `CloseAll.app` from `/Applications` into your **Dock**:
- **Single click**: Quits all open apps immediately.
- **Option + Click**: Opens the Preferences & Whitelist configuration.

### 2. Menu Bar Popover
Click the `✕` icon in your macOS status bar to view:
- Live count of active applications.
- Running apps with icons and process IDs.
- Quick shield toggles to protect or close individual apps.
- **Quit All Apps** and **Reopen** buttons.

### 3. Command Line & Automation
Run `closeall` from any shell:
```bash
closeall --quit-now    # Instantly quit all open applications
closeall -q --force    # Force-kill all open applications (SIGKILL, unsaved work is lost)
closeall --undo        # Restore apps closed in the previous session
closeall --settings    # Open Preferences & Whitelist window
closeall --help        # Display CLI help
```

---

## 🛡️ macOS Gatekeeper First-Launch Note

Because CloseAll is free open-source software distributed without an expensive Apple Developer ID certificate ($99/year), macOS Gatekeeper may display:
> *"CloseAll.app cannot be opened because it is from an unidentified developer."*

### How to open it on first launch:
- **Option 1**: Right-click `CloseAll.app` in Finder -> select **Open** -> click **Open**. *(Only needed once!)*
- **Option 2**: Run this in Terminal:
  ```bash
  xattr -cr /Applications/CloseAll.app
  ```

---

## ⚙️ Project Structure

```
MacAppCloseAllOpenApp/
├── Sources/
│   ├── Main.swift                # App lifecycle, NSApplicationDelegate, & Dock reopen handling
│   ├── AppManager.swift          # Process discovery, progressive polling, multi-stage termination, & undo
│   ├── SettingsManager.swift     # UserDefaults persistence, settings, & whitelist management
│   └── Views/
│       ├── MenuBarView.swift     # SwiftUI live menu bar popover dashboard
│       ├── QuickHUDView.swift    # Floating translucent feedback HUD overlay
│       └── SettingsView.swift    # Preferences & whitelist editor
├── Resources/
│   ├── AppIcon.icns              # Multi-resolution macOS iconset (16x16 to 1024x1024)
│   └── Info.plist                # App bundle metadata
├── Casks/
│   └── closeall.rb               # Homebrew cask recipe
├── scripts/
│   ├── build.sh                  # One-step compilation and ad-hoc code-signing
│   ├── install.sh                # /Applications deployment script
│   └── package.sh                # Automated DMG, PKG, and ZIP release packaging
├── .github/
│   └── workflows/release.yml     # Automated CI/CD release workflow
├── INSTALL.md                    # In-depth installation guide
├── LICENSE                       # MIT License
└── README.md                     # Documentation & project homepage
```

---

## 🤝 Contributing

Contributions, bug reports, and feature requests are welcome!
1. Fork the Project
2. Create your Feature Branch (`git checkout -b feature/AmazingFeature`)
3. Commit your Changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the Branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

---

## 📄 License

Distributed under the **MIT License**. See [`LICENSE`](LICENSE) for more information.

---

<div align="center">
  <b>Enjoy a cleaner, faster Mac desktop! If you find CloseAll helpful, please give this repository a ⭐️!</b>
</div>
