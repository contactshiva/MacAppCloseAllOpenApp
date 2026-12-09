# 📥 Noteskart MacCare Installation & Setup Guide

Noteskart MacCare is the new name of **CloseAll** (and of the short-lived "Mac Assistant" builds). Until MacCare 2.2 is released, the latest published
download is CloseAll v1.0.0 — see the [Releases page](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases).

---

## Option 1: Disk image (.dmg) — after the 2.2 release
1. Download **`MacCare.dmg`** from [GitHub Releases](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases).
2. Open it and drag **Noteskart MacCare.app** into **Applications**.

## Option 2: Installer package (.pkg) — after the 2.2 release
Download **`MacCare.pkg`** and follow the installer. The app goes to `/Applications/Noteskart MacCare.app`.

## Option 3: Homebrew cask — after the 2.2 release
```bash
brew tap contactshiva/tap https://github.com/contactshiva/MacAppCloseAllOpenApp
brew install --cask maccare
```

## Option 4: Build from source (available now)
Requires macOS 13+ and Xcode 15+ (or the Swift toolchain). No third-party dependencies.
```bash
git clone https://github.com/contactshiva/MacAppCloseAllOpenApp.git
cd MacAppCloseAllOpenApp
swift test               # optional: run the unit tests
./scripts/build.sh       # builds "Noteskart MacCare.app"
./scripts/install.sh     # installs to /Applications and creates the CLI shortcuts
```

---

## 🔄 Upgrading from CloseAll or Mac Assistant
- On first launch MacCare imports your Mac Assistant and CloseAll settings (and Mac Assistant's activity log): protected apps, sound/HUD options,
  force-quit escalation and the "Reopen" list.
- **One behaviour changes:** clicking the Dock icon now opens the main window instead of quitting every app.
  To get the old behaviour back, turn on **Settings → General → Classic CloseAll mode**.
- You can delete `/Applications/CloseAll.app` and `/Applications/Mac Assistant.app` afterwards. The `closeall` and `macassistant` commands and `macassistant://` links keep working.

## 🔐 Full Disk Access (recommended)
Some measurements (Trash, Mail attachments, browser data) need Full Disk Access.
The Dashboard shows a banner with an **Open Settings** button; turn on MacCare in
**System Settings → Privacy & Security → Full Disk Access**, then reopen the app.

## 🛡️ Gatekeeper first-launch notice
MacCare isn't notarized yet, so macOS may block the first launch.
- Right-click **Noteskart MacCare.app** in Finder → **Open** → **Open** (only once), or
- run:
  ```bash
  xattr -cr "/Applications/Noteskart MacCare.app"
  ```

## 💻 Command line
```bash
maccare              # Open the main window
maccare --menubar    # Start quietly in the menu bar only
maccare --quit-now   # Quit all open applications and exit
maccare -q --force   # Force quit all (unsaved work is lost)
maccare --undo       # Reopen the apps closed last time
maccare --settings   # Open Settings
maccare --scan       # Print what cleanup would find (read-only)
open "maccare://smart-scan"   # Links for Shortcuts / Raycast / Alfred — see Settings → Automation
maccare --version    # Print the version
maccare --help       # Show help
```

## 🗑️ Uninstall
```bash
rm -rf "/Applications/Noteskart MacCare.app"
rm -f /usr/local/bin/{maccare,macassistant,closeall} ~/.local/bin/{maccare,macassistant,closeall}
defaults delete com.noteskart.MacCare        # preferences (optional)
rm -rf ~/Library/Logs/MacCare             # activity log (optional)
defaults delete com.onkesh.CloseAll            # old CloseAll preferences, if any (optional)
defaults delete com.onkesh.MacAssistant        # old Mac Assistant preferences, if any (optional)
```
