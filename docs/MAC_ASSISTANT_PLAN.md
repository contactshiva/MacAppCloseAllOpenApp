# Mac Assistant — Product & Engineering Plan

> Evolving **CloseAll** (1-click quit-all menu bar app) into **Mac Assistant**: a free, native, open-source
> Mac care app that cleans space, keeps the Mac healthy, and runs the routine maintenance macOS doesn't
> offer in one place.
>
> Status: **All phases (0–3) built** on 2026-12-09: v2.0 "Cleaner", v2.1 "Care", v2.2 "Automate". Deliberately not built: battery charge limiting, antivirus engine, App Intents (needs an Xcode project — `macassistant://` links cover Shortcuts instead). Remaining for release: Developer ID signing + notarization, new icon, website.

---

## 1. Market research — what exists today

| App | Price | What people use it for | Ideas we take |
| :--- | :--- | :--- | :--- |
| **CleanMyMac** (MacPaw) | $39.95/yr or $119.95 one-time | The market leader. Six modules: *Smart Care, Cleanup, Protection, Performance, Applications, My Clutter*, plus *Space Lens* | One-click "Smart Scan", module layout, Space Lens disk map, login-item manager, app updater |
| **App Cleaner & Uninstaller** (Nektony) | ~$15/yr | Removing apps **and** their leftover files | Uninstaller with leftover detection, "remnants of already-deleted apps" |
| **Pearcleaner** | Free (source-available) | Uninstaller, orphaned files | Bundle-ID based leftover search |
| **OnyX** | Free | Maintenance scripts: caches, Spotlight, LaunchServices, DNS | Maintenance task list (only the ones still useful on modern macOS) |
| **Mole** (`mo`, tw93) | Free, open source CLI | `clean`, `uninstall`, `optimize`, `analyze`, `status`, `purge` (dev build artifacts) | Dev-artifact purge, **move to Trash by default**, `--dry-run`, operations log |
| **PureMac / Depflush** | Free, open source | Junk cleaning, dev caches, leftovers | Developer cache catalogue |
| **DaisyDisk / GrandPerspective** | Paid / free | Visual disk usage map | Sunburst/treemap Space Lens |
| **DevCleaner / ClearDisk / Dev Disk Hygiene** | Free / paid | Xcode DerivedData, simulators, npm/pip/Gradle caches | Developer cleanup module |
| **iStat Menus / Stats** | Paid / free | Menu bar CPU, RAM, disk, network, battery | Live stats in the menu bar popover |
| **Amphetamine** | Free | Keep the Mac awake | "Keep Awake" toggle |
| **Bartender / Ice / Hidden Bar** | Paid / free | Tidy the menu bar | *Out of scope* (separate product category) |
| **AlDente** | Free / paid | Battery charge limit | Show battery health only; charge limiting needs SMC writes → out of scope for v2 |

**Takeaways**
1. Every paid cleaner is built around a **one-click scan → review → clean** flow. Users trust it when they can *see* what will be deleted.
2. The biggest real wins on a dev Mac (like the cleanup you just did for the calorie project) are **developer caches** — Xcode DerivedData, simulators, Gradle, npm/node_modules, Docker, Flutter/pub, Homebrew. Mainstream cleaners cover these poorly; this is our differentiator.
3. Modern macOS guidance (Eclectic Light, Mole docs) says many classic "maintenance scripts" are placebo: purgeable space and Time Machine local snapshots are already managed by the OS; LaunchServices rebuild is limited since Big Sur. **We only ship tasks that fix a real symptom, and label them honestly.**
4. "Antivirus" features in cleaners test poorly. We replace that with a read-only **Security Checkup** (FileVault, Firewall, SIP, Gatekeeper, XProtect version, auto-updates) — honest and useful.

---

## 2. Product vision

**Mac Assistant** — *"Everything your Mac needs to stay fast and tidy, free and native."*

- 100% Swift/SwiftUI, no Electron, no telemetry, no ads, no subscriptions.
- **Safe by design**: preview everything, move to Trash by default, never touch system-protected paths, log every operation.
- Two surfaces:
  - **Main window** (sidebar app) for scans and cleanup.
  - **Menu bar** for live stats + quick actions (Quit All stays one click away).
- CLI (`macassistant`) for Raycast/Alfred/Terminal users — keeps CloseAll's `--quit-now` / `--undo` working.

---

## 3. Feature modules

Priority: **P0** = v2.0 launch, **P1** = v2.1, **P2** = later.

### 3.1 Dashboard / Smart Scan — P0
- One "Scan" button runs: junk scan, dev-cache scan, large/old files summary, login-items count, memory pressure, disk free, Security Checkup.
- Result cards: *"14.2 GB of junk found"*, *"3 apps launch at login"*, *"FileVault is off"* — each card links to its module.
- Storage bar like *About This Mac* but with our categories.

### 3.2 Quit Apps (the existing CloseAll) — P0
- Keep: 1-click Quit All, whitelist, graceful → SIGTERM → SIGKILL escalation, Undo/Reopen, HUD + sound.
- Add: per-app **memory & CPU** next to each app; **"Quit apps idle for > N minutes"**; **global hotkey** (e.g. ⌃⌥⌘Q); **Quit-All profiles** ("Focus mode": quit everything except Xcode + Terminal).

### 3.3 Cleanup (System Junk) — P0
Scans only from an **allow-list of known-safe locations**, each with a description and size:

| Category | Locations (examples) |
| :--- | :--- |
| User caches | `~/Library/Caches/*` (per app, skip apps currently running) |
| Logs | `~/Library/Logs`, old crash reports in `~/Library/Logs/DiagnosticReports` |
| Trash | `~/.Trash` (empty with confirmation) |
| Old Downloads | Files in `~/Downloads` not opened in > 90 days (review list, never auto) |
| Installers | `.dmg` / `.pkg` / `.zip` installers in Downloads |
| Mail attachments | `~/Library/Containers/com.apple.mail/Data/Library/Mail Downloads` |
| iOS/iPadOS | Old device backups, iOS software updates (`.ipsw`) |
| Browser caches | Chrome, Safari*, Firefox, Edge, Brave, Arc cache folders |
| QuickLook / thumbnails | `qlmanage -r cache` |

\*Some paths require **Full Disk Access**; the app detects missing access and guides the user to grant it.

### 3.4 Developer Cleanup — P0 (our differentiator)
| Tool | What | How |
| :--- | :--- | :--- |
| Xcode | DerivedData, Archives (keep latest N), iOS DeviceSupport, old docs | file delete |
| Simulators | Unavailable devices, old runtimes | `xcrun simctl delete unavailable`, `xcrun simctl runtime delete --notUsedSinceDays N` |
| CoreSimulator caches | `~/Library/Developer/CoreSimulator/Caches` | file delete |
| Node | `npm cache`, yarn, pnpm store, **stale `node_modules`** in projects untouched for N days | scan chosen project folders |
| Android / Flutter | `~/.gradle/caches`, `~/.android/avd` (list only), `~/.pub-cache`, Flutter `build/` dirs | file delete |
| Python | pip cache, `__pycache__`, stale `.venv` | file delete |
| Rust / Go | `~/.cargo/registry`, `target/` dirs, Go build cache | `go clean -cache` |
| Homebrew | Old versions & downloads | `brew cleanup -s` |
| CocoaPods / SPM | `~/Library/Caches/CocoaPods`, SPM caches | file delete |
| Docker | Dangling images, build cache | `docker system df` + `docker system prune` (confirm) |

Project-artifact scan ("purge") asks the user for root folders (e.g. `~/Documents/app`) and lists `node_modules`, `build`, `.dart_tool`, `target`, `DerivedData`, `.gradle` per project with last-modified date.

### 3.5 Space Lens (disk analyzer) — P0
- Sunburst or treemap of any folder/volume (SwiftUI Canvas), drill-down, reveal in Finder, move to Trash.
- **Large & Old Files**: > 500 MB or not opened in 1 year (uses `kMDItemLastUsedDate`).
- Fast scan with `FileManager` enumerator + concurrent tasks; uses allocated size (APFS clones counted once where possible).

### 3.6 App Uninstaller — P0
- List all apps with size, last-opened date, source (App Store / Homebrew / other).
- Uninstall = app bundle + leftovers found by bundle ID and name in: `~/Library/{Application Support, Caches, Preferences, Containers, Group Containers, Saved Application State, Logs, HTTPStorages, WebKit, LaunchAgents}` and `/Library/...` equivalents.
- **Orphaned leftovers**: support files whose app is no longer installed.
- "Reset app" (delete prefs/caches but keep the app) — fixes misbehaving apps.
- Drag an app onto Mac Assistant's Dock icon to uninstall it.

### 3.7 Startup & Background Items — P0
- List login items and LaunchAgents/LaunchDaemons (user + system) with vendor, path, and code-signing status.
- Disable/enable user LaunchAgents; deep-link to *System Settings → General → Login Items* for items managed by macOS.
- Flag agents whose app has been deleted (orphans).

### 3.8 Performance & Memory — P1
- Live memory pressure, swap used, top processes by RAM/CPU, with Quit button.
- "Free up RAM" is **explained honestly** (macOS manages RAM; `purge` only helps in rare cases) — offered as an advanced task, not a headline feature.

### 3.9 Maintenance Toolbox — P1
Each task shows *when you'd need it* and whether it needs an admin password.

| Task | Command | Admin |
| :--- | :--- | :---: |
| Flush DNS cache | `dscacheutil -flushcache; killall -HUP mDNSResponder` | ✔ |
| Reindex Spotlight | `mdutil -E /` | ✔ |
| Rebuild LaunchServices ("Open With" duplicates) | `lsregister -kill -r -domain local -domain user` | |
| Clear font caches | `atsutil databases -removeUser` | |
| Reset QuickLook | `qlmanage -r && qlmanage -r cache` | |
| Repair home folder permissions | `diskutil resetUserPermissions / $(id -u)` | |
| Verify startup disk | `diskutil verifyVolume /` | |
| Thin Time Machine local snapshots | `tmutil thinlocalsnapshots / <bytes> 4` | ✔ |
| Restart Dock / Finder / menu bar | `killall Dock`, `killall Finder`, `killall SystemUIServer` | |
| Clear clipboard | `NSPasteboard.general.clearContents()` | |

Admin tasks run via one authorization prompt (`osascript ... with administrator privileges` in v2; a signed privileged helper via `SMAppService` later).

### 3.10 Menu Bar Monitor — P1
- Optional compact stats in the menu bar: CPU %, RAM, free disk, network ↑↓, battery.
- Popover: running apps (existing view) + stats + quick actions (Quit All, Keep Awake, Empty Trash, Flush DNS).

### 3.11 Battery & Hardware — P1
- Battery health %, cycle count, condition, charging wattage (`IOKit` / `AppleSmartBattery`).
- Uptime, "restart recommended" after > 14 days.
- Charge-limit (AlDente-style) — **P2 / probably never** (needs SMC writes and a privileged helper).

### 3.12 Keep Awake — P1
- Amphetamine-style toggle: 30 min / 1 h / until app quits / indefinitely, via `IOPMAssertionCreateWithName`.

### 3.13 Privacy — P1
- Clear browser history/cookies (per browser, Safari needs Full Disk Access), Recent Items, Finder recents, QuickLook thumbnails.
- Show which apps have camera / mic / screen-recording permissions (read TCC via System Settings deep links; never edit TCC).

### 3.14 Security Checkup — P1 (read-only)
FileVault (`fdesetup status`), Firewall, SIP (`csrutil status`), Gatekeeper (`spctl --status`), XProtect version, automatic updates on/off, pending macOS updates (`softwareupdate -l`). Each red item links to the right settings pane.

### 3.15 App Updates — P2
- Homebrew: `brew outdated` + upgrade.
- Sparkle apps: read `SUFeedURL` from `Info.plist`, compare appcast version.
- App Store apps: open the App Store Updates page.

### 3.16 Automation & Reminders — P2
- Scheduled Smart Scan (weekly) with a notification, never auto-delete.
- Low disk space alert (< 10%), large Downloads folder alert.
- Shortcuts.app actions via App Intents ("Quit All Apps", "Clean Developer Caches").

### Explicitly out of scope
Antivirus engine, menu-bar icon hiding, window snapping, clipboard manager, duplicate-photo AI. (Duplicate *file* finder is P2.)

---

## 4. Safety rules (non-negotiable)
1. **Allow-list only** — never delete outside defined categories; never touch `/System`, `/usr`, `/bin`, SIP paths.
2. **Preview first** — every clean shows items, sizes, and a checkbox per item.
3. **Trash by default** (`FileManager.trashItem`), permanent delete only for caches and only when the user opts in.
4. **Skip running apps' caches** and anything modified in the last few minutes.
5. **Operations log** at `~/Library/Logs/MacAssistant/operations.log`, visible in the app.
6. **Dry-run** flag for the CLI.
7. No network calls except opt-in update checks.

---

## 5. Architecture

### 5.1 Move from `swiftc` file list to a Swift Package
Today `scripts/build.sh` compiles six files by name. With ~40 new files that won't scale. Proposed layout:

```
Package.swift
Sources/
  MacAssistant/            # App target (AppKit lifecycle + SwiftUI)
    App/                   # Main.swift, AppDelegate, WindowController, MenuBarController
    Features/
      Dashboard/  QuitApps/  Cleanup/  DevCleanup/  SpaceLens/
      Uninstaller/  Startup/  Performance/  Maintenance/
      Monitor/  Battery/  KeepAwake/  Privacy/  Security/
    Shared/                # Design system, HUD, components
  MacAssistantCore/        # UI-free, testable logic
    Scanning/              # FileScanner, SizeCalculator, CleanupRule, CleanupCategory
    System/                # ProcessRunner, PrivilegedRunner, SystemStats (host_statistics), Battery (IOKit)
    Apps/                  # AppManager (existing), InstalledAppsIndex, LeftoverFinder
    Safety/                # PathGuard (allow-list), TrashService, OperationLog
    Settings/              # SettingsManager (+ migration from CloseAll keys)
  macassistant-cli/        # optional separate CLI target (or keep flags in the app binary)
Tests/MacAssistantCoreTests/
```

`build.sh` becomes `swift build -c release --arch arm64 --arch x86_64` + bundle assembly + codesign, so CI and local builds stay the same.

### 5.2 Key building blocks
- **`CleanupRule`** protocol: `id`, `title`, `explanation`, `scan() async -> [CleanupItem]`, `requiresFDA`, `requiresAdmin`, `deleteMode (.trash/.permanent/.command)`. Every category in §3.3/§3.4 is one rule → easy to add more.
- **`PathGuard`**: single gate every delete goes through; refuses anything outside allow-listed roots.
- **`ProcessRunner`**: async wrapper over `Process` with timeout and output capture; `PrivilegedRunner` for admin tasks.
- **`SystemStats`**: `host_statistics64` (CPU/RAM), `statfs` (disk), `getifaddrs` (network), IOKit (battery).
- **Permissions**: Full Disk Access detector (try reading `~/Library/Safari/Bookmarks.plist`), onboarding screen.

### 5.3 App shell
- `LSUIElement` stays **true** (menu bar app) but the app switches to `.regular` activation policy when the main window opens — the same trick `openSettingsWindow()` already uses.
- Main window: `NavigationSplitView` with sidebar sections: Dashboard · Cleanup · Developer · Space Lens · Uninstaller · Startup · Performance · Maintenance · Privacy · Security · Settings.

---

## 6. Rename: CloseAll → Mac Assistant

| Item | From | To |
| :--- | :--- | :--- |
| App name / display name | CloseAll | Mac Assistant |
| Bundle ID | `com.onkesh.CloseAll` | `com.onkesh.MacAssistant` |
| Executable / CLI | `CloseAll` / `closeall` | `MacAssistant` / `macassistant` (keep a `closeall` alias) |
| Defaults keys | `CloseAll_*` | `MacAssistant_*` — **migrate on first launch** by reading the old suite `com.onkesh.CloseAll` |
| Menu bar icon | `xmark.circle` | new symbol, e.g. `wand.and.sparkles` or custom template icon |
| App icon | current | new icon (needed) |
| Cask | `closeall.rb` | `mac-assistant.rb` (+ keep old cask pointing to new one for a while) |
| Release assets / workflow | `CloseAll.dmg` … | `MacAssistant.dmg` … |
| README, INSTALL, website, SECURITY, templates | CloseAll | Mac Assistant ("formerly CloseAll") |
| GitHub repo | `MacAppCloseAllOpenApp` | consider renaming to `MacAssistant` (GitHub redirects old URLs) |

Name note: an older open-source project called **"MacAssistant"** (a Google Assistant client for macOS) exists. Not a blocker for a free app, but "Mac Assistant" is generic and hard to search for. Alternatives if you want a stronger brand: *MacTidy*, *Mac Care Kit*, *Tidy Assistant*.

Behaviour change to decide: today **clicking the Dock icon instantly quits all apps**. In Mac Assistant the Dock click should **open the main window**; Quit All moves to the menu bar, hotkey, and CLI. Keep a setting "Dock click quits all apps (classic CloseAll)" for existing users.

---

## 7. Roadmap

| Phase | Scope | Rough size |
| :--- | :--- | :--- |
| **0. Foundation** ✅ | SwiftPM migration, folder layout, rename + defaults migration, new main window shell, `ProcessRunner`, `PathGuard`, `OperationLog`, FDA onboarding | 1 sprint |
| **1. v2.0 "Cleaner"** ✅ | Dashboard/Smart Scan, Quit Apps upgrades, System Junk, Developer Cleanup, Space Lens, Uninstaller, Startup Items | 2–3 sprints |
| **2. v2.1 "Care"** ✅ | Maintenance toolbox, Menu bar monitor, Performance, Battery, Keep Awake, Privacy, Security Checkup | 2 sprints |
| **3. v2.2 "Automate"** ✅ | App updates, scheduled scans & alerts, App Intents/Shortcuts, duplicate finder, universal binary | 1–2 sprints |
| **Release hygiene** | Developer ID signing + notarization (ad-hoc signing triggers Gatekeeper warnings and FDA is awkward without a stable signature), new icon, website page, Homebrew cask | parallel |

### Testing
- Unit tests in `MacAssistantCoreTests` for every `CleanupRule` against a fake home directory in a temp folder.
- `PathGuard` tests that try to escape the allow-list (`..`, symlinks, `/System`).
- Manual QA checklist per release on a fresh user account.

---

## 8. Open decisions for you
1. Final name: **Mac Assistant** vs a more searchable brand.
2. Dock click behaviour: open window (recommended) vs keep instant quit.
3. Minimum macOS: stay on 13 Ventura, or raise to 14 Sonoma (newer SwiftUI APIs, `SMAppService` improvements).
4. Pay for an Apple Developer ID ($99/yr) for notarization — strongly recommended for a cleaner that asks for Full Disk Access.
5. Rename the GitHub repo now or at v2.0 release.

---

### Sources
- [Macworld — Best Mac cleaner tested](https://www.macworld.com/article/673271/best-mac-cleaner-tested-compared.html)
- [CleanMyMac review 2026 (All About Cookies)](https://allaboutcookies.org/cleanmymac-x-review)
- [MacRumors — Redesigned CleanMyMac](https://www.macrumors.com/2024/10/16/macpaw-releases-redesigned-cleanmymac/)
- [Mole README (tw93/mole)](https://github.com/tw93/Mole)
- [Free Mac cleanup tools compared (Mole blog)](https://mole.fit/blog/free-mac-cleanup-tools)
- [AlternativeTo — CleanMyMac alternatives](https://alternativeto.net/software/cleanmymac/?platform=mac)
- [Apple Developer Forums — cleaning ~/Library/Developer](https://developer.apple.com/forums/thread/812408)
- [ClearDisk README (developer caches)](https://raw.githubusercontent.com/bysiber/cleardisk/main/README.md)
- [Eclectic Light — What space is purgeable](https://eclecticlight.co/2026/11/25/what-space-is-purgeable-and-how-to-purge-it/)
- [Eclectic Light — Caches and purging in macOS Tahoe](https://eclecticlight.co/2026/09/02/caches-and-purging-in-macos-tahoe/)
- [Mole — Run Mac maintenance safely](https://mole.fit/blog/how-to-run-mac-maintenance-safely)
- [MacPaw — CleanMyMac maintenance tasks](https://macpaw.com/support/cleanmymac/knowledgebase/maintenance-tasks)
- [Timing — Best Mac menu bar apps](https://timingapp.com/blog/best-mac-menu-bar-apps/)
