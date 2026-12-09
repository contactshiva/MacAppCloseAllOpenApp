# 📥 Mac Assistant Installation & Setup Guide

Mac Assistant is the new name of **CloseAll**. Until Mac Assistant 2.0 is released, the latest published
download is CloseAll v1.0.0 — see the [Releases page](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases).

---

## Option 1: Disk image (.dmg) — after the 2.0 release
1. Download **`MacAssistant.dmg`** from [GitHub Releases](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases).
2. Open it and drag **Mac Assistant.app** into **Applications**.

## Option 2: Installer package (.pkg) — after the 2.0 release
Download **`MacAssistant.pkg`** and follow the installer. The app goes to `/Applications/Mac Assistant.app`.

## Option 3: Homebrew cask — after the 2.0 release
```bash
brew tap contactshiva/tap https://github.com/contactshiva/MacAppCloseAllOpenApp
brew install --cask mac-assistant
```

## Option 4: Build from source (available now)
Requires macOS 13+ and Xcode 15+ (or the Swift toolchain). No third-party dependencies.
```bash
git clone https://github.com/contactshiva/MacAppCloseAllOpenApp.git
cd MacAppCloseAllOpenApp
swift test               # optional: run the unit tests
./scripts/build.sh       # builds "Mac Assistant.app"
./scripts/install.sh     # installs to /Applications and creates the CLI shortcuts
```

---

## 🔄 Upgrading from CloseAll
- On first launch Mac Assistant imports your CloseAll settings: protected apps, sound/HUD options,
  force-quit escalation and the "Reopen" list.
- **One behaviour changes:** clicking the Dock icon now opens the main window instead of quitting every app.
  To get the old behaviour back, turn on **Settings → General → Classic CloseAll mode**.
- You can delete `/Applications/CloseAll.app` afterwards. The `closeall` command keeps working as an alias.

## 🔐 Full Disk Access (recommended)
Some measurements (Trash, Mail attachments, browser data) need Full Disk Access.
The Dashboard shows a banner with an **Open Settings** button; turn on Mac Assistant in
**System Settings → Privacy & Security → Full Disk Access**, then reopen the app.

## 🛡️ Gatekeeper first-launch notice
Mac Assistant isn't notarized yet, so macOS may block the first launch.
- Right-click **Mac Assistant.app** in Finder → **Open** → **Open** (only once), or
- run:
  ```bash
  xattr -cr "/Applications/Mac Assistant.app"
  ```

## 💻 Command line
```bash
macassistant              # Open the main window
macassistant --menubar    # Start quietly in the menu bar only
macassistant --quit-now   # Quit all open applications and exit
macassistant -q --force   # Force quit all (unsaved work is lost)
macassistant --undo       # Reopen the apps closed last time
macassistant --settings   # Open Settings
macassistant --scan       # Print what cleanup would find (read-only)
open "macassistant://smart-scan"   # Links for Shortcuts / Raycast / Alfred — see Settings → Automation
macassistant --version    # Print the version
macassistant --help       # Show help
```

## 🗑️ Uninstall
```bash
rm -rf "/Applications/Mac Assistant.app"
rm -f /usr/local/bin/macassistant /usr/local/bin/closeall ~/.local/bin/macassistant ~/.local/bin/closeall
defaults delete com.onkesh.MacAssistant        # preferences (optional)
rm -rf ~/Library/Logs/MacAssistant             # activity log (optional)
defaults delete com.onkesh.CloseAll            # old CloseAll preferences, if any (optional)
```
