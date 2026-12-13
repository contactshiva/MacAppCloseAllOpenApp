import AppKit
import SwiftUI

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) var shared: AppDelegate?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var settingsWindow: NSWindow?
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self

        let args = CommandLine.arguments

        // Command line helper flags
        if args.contains("--help") || args.contains("-h") {
            printUsage()
            exit(0)
        }

        if args.contains("--quit-now") || args.contains("-q") {
            let force = args.contains("--force") || args.contains("-f")
            AppManager.shared.quitAll(force: force) { count, pending in
                print("CloseAll: Successfully closed \(count) application(s).")
                if !pending.isEmpty {
                    print("CloseAll: \(pending.count) app(s) waiting for unsaved document confirmation: \(pending.joined(separator: ", "))")
                }
                exit(0)
            }
            return
        }

        if args.contains("--undo") || args.contains("-u") {
            AppManager.shared.undoLastQuit { count in
                print("CloseAll: Reopened \(count) application(s).")
                exit(0)
            }
            return
        }

        let isOptionKeyPressed = NSEvent.modifierFlags.contains(.option)
        let isSettingsArg = args.contains("--settings") || args.contains("-s")

        if isSettingsArg || isOptionKeyPressed {
            openSettingsWindow()
            setupStatusBar()
            return
        }

        // Setup Menu Bar status item
        setupStatusBar()

        // Check if launched in Dock instant-action mode
        let launchedFromDock = !args.contains("--daemon") && !args.contains("--menubar")
        if launchedFromDock {
            handleDockOrExternalTrigger()
        }
    }

    // MARK: - Dock & External Reopen Handling
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        handleDockOrExternalTrigger()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if NSEvent.modifierFlags.contains(.option) {
            openSettingsWindow()
        }
    }

    public func handleDockOrExternalTrigger() {
        let isOptionKeyPressed = NSEvent.modifierFlags.contains(.option)
        if isOptionKeyPressed {
            openSettingsWindow()
            return
        }

        if SettingsManager.shared.dockActionInstantQuit {
            AppManager.shared.refreshApps()
            let targetCount = AppManager.shared.closableRegularApps.count
            if targetCount > 0 {
                AppManager.shared.quitAll(force: false)
            } else {
                HUDController.shared.show(message: "All applications already closed!", icon: "checkmark.circle.fill")
            }
        } else {
            if let button = statusItem?.button {
                togglePopover(button)
            } else {
                openSettingsWindow()
            }
        }
    }

    private func setupStatusBar() {
        guard statusItem == nil else { return }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            if let symbol = NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: "CloseAll")?.withSymbolConfiguration(config) {
                button.image = symbol
            } else {
                button.title = "✕"
            }
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "CloseAll: 1-Click Quit All Applications"
        }

        let popover = NSPopover()
        popover.contentSize = NSSize(width: 340, height: 490)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: MenuBarView())
        self.popover = popover
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let currentEvent = NSApp.currentEvent else { return }

        let isRightClick = currentEvent.type == .rightMouseUp
        let isOptionClick = currentEvent.modifierFlags.contains(.option)
        let singleClickQuits = SettingsManager.shared.singleClickMenuBarQuits

        if singleClickQuits && !isRightClick && !isOptionClick {
            // Instant 1-click quit directly from menu bar icon!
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

    public func openSettingsWindow() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 380),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "CloseAll Preferences"
            window.center()
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView())
            self.settingsWindow = window
        }

        NSApp.setActivationPolicy(.regular)
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func printUsage() {
        print("""
        CloseAll - 1-Click Quit All Applications for macOS
        
        Usage:
          CloseAll                  Launch application (Menu Bar / Dock mode)
          CloseAll --quit-now, -q   Immediately quit all open applications and exit
          CloseAll -q --force       Force quit all open applications (unsaved work is lost)
          CloseAll --undo, -u       Re-launch recently closed applications
          CloseAll --settings, -s   Open the settings & whitelist configuration window
          CloseAll --help, -h       Show this help message
        """)
    }
}
