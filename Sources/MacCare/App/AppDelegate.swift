import AppKit
import SwiftUI
import MacCareCore
import Combine

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static private(set) var shared: AppDelegate?

    static func main() {
        let args = CommandLine.arguments
        // Answer pure-CLI flags before touching AppKit so they work from any terminal.
        if args.contains("--help") || args.contains("-h") {
            printUsage()
            exit(0)
        }
        if args.contains("--version") || args.contains("-v") {
            print("\(AppInfo.productName) \(AppInfo.version)")
            exit(0)
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var mainWindow: NSWindow?
    private var statsCancellables = Set<AnyCancellable>()
    private var statsRunning = false
    private var launchedByURL = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURLEvent(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleURLEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: string) else { return }
        launchedByURL = true
        // Run after launch finishes so the menu bar and settings are ready.
        DispatchQueue.main.async { AutomationController.shared.handle(url) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self

        let args = CommandLine.arguments

        if args.contains("--quit-now") || args.contains("-q") {
            let force = args.contains("--force") || args.contains("-f")
            AppManager.shared.quitAll(force: force) { count, pending in
                print("MacCare: Successfully closed \(count) application(s).")
                if !pending.isEmpty {
                    print("MacCare: \(pending.count) app(s) waiting for unsaved document confirmation: \(pending.joined(separator: ", "))")
                }
                exit(0)
            }
            return
        }

        if args.contains("--scan") {
            runScanReport()
            return
        }

        if args.contains("--undo") || args.contains("-u") {
            AppManager.shared.undoLastQuit { count in
                print("MacCare: Reopened \(count) application(s).")
                exit(0)
            }
            return
        }

        setupStatusBar()
        HotKeyManager.shared.start()
        AutomationController.shared.start()

        // Started by macOS at login: stay quietly in the menu bar.
        if AutomationController.launchedAsLoginItem { return }

        if args.contains("--settings") || args.contains("-s") {
            openMainWindow(section: .settings)
            return
        }

        // --menubar / --daemon: start quietly in the menu bar (e.g. as a login item).
        if args.contains("--menubar") || args.contains("--daemon") {
            return
        }

        // If a maccare:// link launched us, its event arrives right after launch: let it run instead
        // of also opening the window (or, in classic mode, quitting everything).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self, !self.launchedByURL else { return }
            self.handleDockOrExternalTrigger()
        }
    }

    // MARK: - Dock & External Reopen Handling
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        handleDockOrExternalTrigger()
        return false
    }

    /// Dock click / Spotlight launch. Opens the main window, unless the user opted into
    /// classic CloseAll behaviour (instant Quit All). Holding Option always opens the window.
    public func handleDockOrExternalTrigger() {
        let isOptionKeyPressed = NSEvent.modifierFlags.contains(.option)
        guard SettingsManager.shared.dockActionInstantQuit, !isOptionKeyPressed else {
            openMainWindow()
            return
        }

        AppManager.shared.refreshApps()
        if AppManager.shared.closableRegularApps.isEmpty {
            HUDController.shared.show(message: "All applications already closed!", icon: "checkmark.circle.fill")
        } else {
            AppManager.shared.quitAll(force: false)
        }
    }

    // MARK: - Menu Bar
    private func setupStatusBar() {
        guard statusItem == nil else { return }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            if let symbol = NSImage(systemSymbolName: "heart.text.square", accessibilityDescription: "MacCare")?.withSymbolConfiguration(config) {
                symbol.isTemplate = true
                button.image = symbol
            } else {
                button.title = "MC"
            }
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = AppInfo.productName
        }

        // Optional live CPU / memory next to the icon.
        SettingsManager.shared.$menuBarStats
            .removeDuplicates()
            .sink { [weak self] enabled in self?.setMenuBarStats(enabled) }
            .store(in: &statsCancellables)
        LiveStatsModel.shared.$snapshot
            .sink { [weak self] snapshot in self?.updateStatusTitle(snapshot) }
            .store(in: &statsCancellables)

        let popover = NSPopover()
        popover.contentSize = NSSize(width: 340, height: 560)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: MenuBarView())
        self.popover = popover
    }

    private func setMenuBarStats(_ enabled: Bool) {
        if enabled && !statsRunning {
            LiveStatsModel.shared.start()
            statsRunning = true
        } else if !enabled && statsRunning {
            LiveStatsModel.shared.stop()
            statsRunning = false
        }
        updateStatusTitle(LiveStatsModel.shared.snapshot)
    }

    private func updateStatusTitle(_ snapshot: LiveStats.Snapshot?) {
        guard let button = statusItem?.button else { return }
        guard SettingsManager.shared.menuBarStats, let snapshot = snapshot else {
            button.title = ""
            button.imagePosition = .imageOnly
            return
        }
        let mem = snapshot.memory.map { String(format: "%.0f%%", $0.usedFraction * 100) } ?? "—"
        button.title = String(format: " %.0f%% · %@", snapshot.cpuPercent, mem)
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        button.imagePosition = .imageLeading
        button.toolTip = "MacCare — CPU \(String(format: "%.0f%%", snapshot.cpuPercent)), memory \(mem) used"
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let currentEvent = NSApp.currentEvent else { return }

        let isRightClick = currentEvent.type == .rightMouseUp
        let isOptionClick = currentEvent.modifierFlags.contains(.option)

        if SettingsManager.shared.singleClickMenuBarQuits && !isRightClick && !isOptionClick {
            AppManager.shared.quitAll()
        } else {
            togglePopover(sender)
        }
    }

    public func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover = popover else { return }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            AppManager.shared.refreshApps()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    // MARK: - Main Window
    func openMainWindow(section: AppSection? = nil) {
        popover?.performClose(nil)
        if let section = section {
            NavigationModel.shared.selection = section
        }

        if mainWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1000, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = AppInfo.productName
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: MainWindowView())
            window.setFrameAutosaveName("MacCareMainWindow")
            if !window.setFrameUsingName("MacCareMainWindow") {
                window.center()
            }
            mainWindow = window
        }

        // Show a Dock icon + app menu while the window is open; go back to menu-bar-only when closed.
        NSApp.setActivationPolicy(.regular)
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Kept for callers of the old API.
    public func openSettingsWindow() {
        openMainWindow(section: .settings)
    }

    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === mainWindow else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    /// Read-only: prints what System Junk and Developer Cleanup would find. Never removes anything.
    private func runScanReport() {
        Task { @MainActor in
            let context = CleanupStore.makeContext()
            let categories = await CleanupEngine.scan(SystemJunkRules.all + DeveloperRules.all, context: context)
            for category in categories {
                let note = category.note.map { "  (\($0))" } ?? ""
                print("\(category.title): \(ByteFormat.string(category.totalSize)) in \(category.items.count) items, \(ByteFormat.string(category.defaultSelectedSize)) pre-selected\(note)")
                for item in category.items.prefix(5) {
                    print("    \(item.selectedByDefault ? "[x]" : "[ ]") \(item.title)  \(item.size.map(ByteFormat.string) ?? "-")")
                }
            }
            let total = categories.reduce(Int64(0)) { $0 + $1.defaultSelectedSize }
            print("Pre-selected total: \(ByteFormat.string(total)) (nothing was removed)")
            exit(0)
        }
    }

    private static func printUsage() {
        print("""
        Noteskart MacCare (formerly CloseAll) - Mac care from your menu bar

        Usage:
          maccare                  Launch the app (opens the main window)
          maccare --menubar        Launch quietly in the menu bar only
          maccare --quit-now, -q   Immediately quit all open applications and exit
          maccare --force, -f      With --quit-now: force quit (unsaved work is lost)
          maccare --undo, -u       Re-launch the applications closed last time
          maccare --settings, -s   Open Settings
          maccare --scan           Print what cleanup would find (read-only)
            (the old 'macassistant' and 'closeall' commands are kept as aliases)
          open "maccare://quit-all?profile=Coding"   Links for Shortcuts, Raycast, Alfred
            (quit-all, undo, smart-scan, open/<section>, keep-awake?minutes=30, keep-awake?off, maintenance/<task>)
          maccare --version, -v    Print the version
          maccare --help, -h       Show this help message

        The 'closeall' command is kept as an alias.
        """)
    }
}
