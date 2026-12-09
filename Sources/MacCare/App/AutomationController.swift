import AppKit
import ServiceManagement
import UserNotifications
import MacCareCore

/// Handles maccare:// links, background checks (weekly scan, low disk) and launch at login.
@MainActor
final class AutomationController: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AutomationController()

    private var timer: Timer?

    // MARK: - URL actions

    func handle(_ url: URL) {
        guard let command = AutomationCommand.parse(url) else {
            OperationLog.shared.record("url-ignored", url.absoluteString)
            return
        }
        OperationLog.shared.record("url", url.absoluteString)
        perform(command)
    }

    func perform(_ command: AutomationCommand) {
        switch command {
        case .quitAll(let force, let profileName):
            let profile = profileName.flatMap { SettingsManager.shared.profile(named: $0) }
            if profileName != nil && profile == nil {
                HUDController.shared.show(message: "No Quit-All profile named “\(profileName!)”", icon: "exclamationmark.triangle.fill")
                return
            }
            if !SettingsManager.shared.allowURLQuit && !confirmQuitFromLink(force: force, profile: profile) { return }
            AppManager.shared.refreshApps()
            AppManager.shared.quitAll(force: force, alsoKeep: Set(profile?.keepBundleIDs ?? []))
        case .undoQuit:
            AppManager.shared.undoLastQuit()
        case .smartScan:
            AppDelegate.shared?.openMainWindow(section: .dashboard)
            Task { await Self.runSmartScan() }
        case .open(let name):
            let section = AppSection.allCases.first {
                $0.rawValue.lowercased() == name.lowercased() || $0.title.lowercased().replacingOccurrences(of: " ", with: "-") == name.lowercased()
            } ?? .dashboard
            AppDelegate.shared?.openMainWindow(section: section)
        case .keepAwake(let minutes):
            // Clamp: a link could pass any number (and Int overflow would crash).
            let safeMinutes = minutes.map { min(max($0, 1), 24 * 60) }
            KeepAwake.shared.start(duration: safeMinutes.map { TimeInterval($0) * 60 })
            HUDController.shared.show(message: safeMinutes.map { "Keeping awake for \($0) min" } ?? "Keeping awake", icon: "cup.and.saucer.fill")
        case .keepAwakeOff:
            KeepAwake.shared.stop()
            HUDController.shared.show(message: "Keep Awake off", icon: "moon.zzz.fill")
        case .maintenance(let id):
            guard let task = MaintenanceStore.shared.tasks.first(where: { $0.id == id }) else { return }
            if task.requiresAdmin {
                // Tasks that need the admin password always start from the app, never silently from a link.
                AppDelegate.shared?.openMainWindow(section: .maintenance)
            } else if !SettingsManager.shared.allowURLQuit && !confirmFromLink(title: "Run “\(task.title)”?", detail: task.effect) {
                return
            } else {
                Task {
                    await MaintenanceStore.shared.run(task)
                    let ok = MaintenanceStore.shared.results[task.id]?.succeeded == true
                    HUDController.shared.show(message: ok ? "\(task.title): done" : "\(task.title) failed", icon: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                }
            }
        }
    }

    private func confirmFromLink(title: String, detail: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "A link or shortcut asked MacCare to do this. \(detail)\n\nYou can allow links to act without asking in Settings → Automation."
        alert.addButton(withTitle: "Run")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// A web page could open a maccare:// link, so quitting apps from a link asks first unless allowed in Settings.
    private func confirmQuitFromLink(force: Bool, profile: QuitProfile?) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = force ? "Force quit all apps?" : "Quit all apps?"
        alert.informativeText = "A link or shortcut asked MacCare to quit your open apps"
            + (profile.map { " (keeping the “\($0.name)” profile’s apps)" } ?? "")
            + ". You can allow this without asking in Settings → Automation."
        alert.addButton(withTitle: force ? "Force Quit All" : "Quit All")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: - Background checks

    func start() {
        UNUserNotificationCenter.current().delegate = self
        timer?.invalidate()
        // First check a minute after launch, then every 30 minutes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
            Task { @MainActor in await self?.runChecks() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.runChecks() }
        }
    }

    func runChecks() async {
        let settings = SettingsManager.shared
        if settings.lowDiskAlert, let space = SystemInfo.volumeSpace(),
           AlertPolicy.shouldAlertLowDisk(space, thresholdPercent: settings.lowDiskPercent, lastAlert: settings.lastLowDiskAlert) {
            settings.lastLowDiskAlert = Date()
            await notify(title: "Your startup disk is almost full",
                         body: "Only \(ByteFormat.string(space.available)) free. Open MacCare to find space you can reclaim.",
                         section: .cleanup)
        }
        if settings.weeklyScan, AlertPolicy.shouldRunWeeklyScan(lastScan: settings.lastAutoScan) {
            settings.lastAutoScan = Date()
            let bytes = await Self.runSmartScan()
            if AlertPolicy.scanWorthNotifying(bytes: bytes) {
                await notify(title: "\(ByteFormat.string(bytes)) can be cleaned up",
                             body: "Your weekly scan found junk and developer caches. Nothing was removed — review it in MacCare.",
                             section: .dashboard)
            }
        }
    }

    /// Read-only scan of the modules Smart Scan covers. Returns the pre-selected total.
    @discardableResult
    static func runSmartScan() async -> Int64 {
        async let a: Void = CleanupStore.systemJunk.scan()
        async let b: Void = CleanupStore.developer.scan()
        async let c: Void = StartupStore.shared.load()
        async let d: Void = SecurityStore.shared.load()
        _ = await (a, b, c, d)
        return CleanupStore.systemJunk.selectedSize + CleanupStore.developer.selectedSize
    }

    private func notify(title: String, body: String, section: AppSection) async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = ["section": section.rawValue]
        try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        OperationLog.shared.record("notification", title)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let raw = response.notification.request.content.userInfo["section"] as? String
        await MainActor.run {
            AppDelegate.shared?.openMainWindow(section: raw.flatMap(AppSection.init(rawValue:)) ?? .dashboard)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    // MARK: - Launch at login

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                OperationLog.shared.record(newValue ? "login-item-on" : "login-item-off")
            } catch {
                OperationLog.shared.record("login-item-failed", error.localizedDescription)
            }
        }
    }

    /// Needs approval in System Settings → General → Login Items (macOS asks the first time).
    var launchAtLoginNeedsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// True when macOS started us as a login item (then we stay in the menu bar instead of opening a window).
    static var launchedAsLoginItem: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
