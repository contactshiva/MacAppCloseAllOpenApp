# 📥 CloseAll Installation & Setup Guide

This guide covers all methods to install, configure, and troubleshoot **CloseAll** on macOS.

---

## ⚡️ Quick Install Options

### Option 1: Apple Disk Image (.dmg) — *Recommended for Most Users*
1. Download **[`CloseAll.dmg`](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/latest/download/CloseAll.dmg)** from GitHub Releases.
2. Double-click `CloseAll.dmg` to open it.
3. Drag **CloseAll.app** into the **Applications** folder shortcut.
4. *(Optional & Recommended)* Drag `CloseAll.app` from `/Applications` into your **macOS Dock**.

---

### Option 2: macOS Installer Package (.pkg) — *Best for Managed Macs*
1. Download **[`CloseAll.pkg`](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/latest/download/CloseAll.pkg)**.
2. Double-click `CloseAll.pkg` and follow the on-screen installer prompts.
3. CloseAll will be cleanly installed to `/Applications/CloseAll.app`.

---

### Option 3: Portable ZIP Archive
1. Download **[`CloseAll-v1.0.1.zip`](https://github.com/contactshiva/MacAppCloseAllOpenApp/releases/latest/download/CloseAll-v1.0.1.zip)**.
2. Unzip the file and move `CloseAll.app` to your `/Applications` directory.

---

### Option 4: Homebrew Cask (Terminal Power Users)
Install via Homebrew:
```bash
brew tap contactshiva/tap https://github.com/contactshiva/MacAppCloseAllOpenApp
brew install --cask closeall
```

---

### Option 5: Compile From Source
CloseAll has zero third-party dependencies and uses pure Swift 6 and SwiftUI:
```bash
# Clone the repository
git clone https://github.com/contactshiva/MacAppCloseAllOpenApp.git
cd MacAppCloseAllOpenApp

# Compile the native Apple Silicon binary
./scripts/build.sh

# Install to /Applications and create CLI symlink
./scripts/install.sh
```

---

## 🚀 Setting Up 1-Click Dock Action

The fastest way to use CloseAll is directly from your macOS Dock:

1. Open **Finder** and navigate to **Applications** (`/Applications`).
2. Locate **CloseAll.app** and drag its icon into your **macOS Dock**.
3. **Single click the Dock icon**:
   - All open applications immediately quit.
   - A floating visual HUD confirms the count of closed apps.
   - A subtle confirmation chime plays.
4. **Hold `Option` while clicking**:
   - Opens the Preferences & Whitelist management window.

---

## 🛡️ macOS Gatekeeper & Security Notice

Because CloseAll is distributed as a free, open-source application without an Apple Developer subscription ($99/year), macOS Gatekeeper displays a security notice the first time you open it:

> *"CloseAll.app cannot be opened because it is from an unidentified developer."*

### How to Open It (Choose One):

#### Method A: Right-Click (No Terminal Required)
1. Open **Finder** and go to **Applications**.
2. **Right-click** (or Control-click) `CloseAll.app` and select **Open**.
3. Click **Open** in the dialog window.
4. macOS will remember your choice, and you will never see this prompt again.

#### Method B: One-Line Terminal Command
Run this in Terminal:
```bash
xattr -cr /Applications/CloseAll.app
```

---

## 💻 Command Line Interface (CLI)

CloseAll includes a lightweight CLI tool (`closeall`) that you can trigger from Terminal, Alfred, Raycast, or macOS Shortcuts:

```bash
# Immediately quit all open applications
closeall --quit-now

# Force quit all open applications immediately (SIGKILL, unsaved work is lost)
closeall --quit-now --force

# Undo / Reopen recently closed applications
closeall --undo

# Open settings and whitelist manager
closeall --settings

# Show usage help
closeall --help
```

---

## 🗑️ Uninstallation

CloseAll leaves virtually no footprint on your system:

```bash
# 1. Remove application
rm -rf /Applications/CloseAll.app

# 2. Remove CLI symlink (if created)
rm -f /usr/local/bin/closeall ~/.local/bin/closeall

# 3. Remove preferences (optional)
defaults delete com.onkesh.CloseAll
```
