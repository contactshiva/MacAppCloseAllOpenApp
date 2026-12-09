import AppKit
import Combine
import MacCareCore

public struct AppItem: Identifiable, Hashable {
    public let id: pid_t
    public let name: String
    public let bundleIdentifier: String
    public let icon: NSImage
    public let bundleURL: URL?
    public let activationPolicy: NSApplication.ActivationPolicy

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func == (lhs: AppItem, rhs: AppItem) -> Bool {
        lhs.id == rhs.id
    }
}

public struct ClosedAppRecord {
    public let name: String
    public let bundleIdentifier: String
    public let bundleURL: URL?
}

public final class AppManager: ObservableObject {
    public static let shared = AppManager()

    @Published public private(set) var regularApps: [AppItem] = []
    @Published public private(set) var accessoryApps: [AppItem] = []
    @Published public private(set) var lastQuitApps: [ClosedAppRecord] = []
    @Published public private(set) var isQuitting: Bool = false
    @Published public private(set) var lastQuitCount: Int = 0
    @Published public private(set) var pendingSavePromptApps: [String] = []

    private let kLastQuitAppsKey = SettingsManager.Keys.lastQuitApps
    private var cancellables = Set<AnyCancellable>()
    private let workspace = NSWorkspace.shared
    private let selfPID = ProcessInfo.processInfo.processIdentifier

    private init() {
        self.lastQuitApps = loadLastQuitApps()
        refreshApps()
        setupWorkspaceObservers()

        // Re-filter when settings change
        SettingsManager.shared.$whitelistedBundleIDs
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    private func saveLastQuitApps(_ apps: [ClosedAppRecord]) {
        let serialized = apps.map { [
            "name": $0.name,
            "bundleID": $0.bundleIdentifier,
            "url": $0.bundleURL?.absoluteString ?? ""
        ] }
        UserDefaults.standard.set(serialized, forKey: kLastQuitAppsKey)
    }

    private func loadLastQuitApps() -> [ClosedAppRecord] {
        guard let list = UserDefaults.standard.array(forKey: kLastQuitAppsKey) as? [[String: String]] else {
            return []
        }
        return list.compactMap { dict in
            guard let name = dict["name"], let bundleID = dict["bundleID"] else { return nil }
            let url = dict["url"].flatMap { $0.isEmpty ? nil : URL(string: $0) }
            return ClosedAppRecord(name: name, bundleIdentifier: bundleID, bundleURL: url)
        }
    }

    /// When each running app was last brought to the front (only known since MacCare started).
    private var lastActivated: [pid_t: Date] = [:]
    private let trackingStarted = Date()

    /// Minutes since the app was last in front. Apps not activated since MacCare started count from
    /// the later of their launch and MacCare's start, so a fresh launch never makes everything "idle".
    public func idleMinutes(_ item: AppItem) -> Int {
        let running = NSRunningApplication(processIdentifier: item.id)
        if running?.isActive == true { return 0 }
        let reference = lastActivated[item.id] ?? max(running?.launchDate ?? trackingStarted, trackingStarted)
        return Int(Date().timeIntervalSince(reference) / 60)
    }

    /// Unprotected regular apps not used for at least `minutes` (never the frontmost app).
    public func idleApps(minutes: Int) -> [AppItem] {
        closableRegularApps.filter { idleMinutes($0) >= minutes }
    }

    private func setupWorkspaceObservers() {
        let notificationCenter = workspace.notificationCenter
        notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.lastActivated[app.processIdentifier] = Date()
            }
        }
        notificationCenter.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            // Leaving an app also counts as "last used now".
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.lastActivated[app.processIdentifier] = Date()
            }
        }
        notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshApps()
        }
        notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshApps()
        }
    }

    public func refreshApps() {
        let running = workspace.runningApplications

        var regularList: [AppItem] = []
        var accessoryList: [AppItem] = []

        for app in running {
            guard !app.isTerminated, app.processIdentifier != selfPID else { continue }
            guard let name = app.localizedName, !name.isEmpty else { continue }
            let bundleID = app.bundleIdentifier ?? "unknown.\(app.processIdentifier)"

            let icon: NSImage
            if let appIcon = app.icon {
                icon = appIcon
            } else if let bundleURL = app.bundleURL {
                icon = workspace.icon(forFile: bundleURL.path)
            } else {
                icon = NSImage(size: NSSize(width: 32, height: 32))
            }

            let item = AppItem(
                id: app.processIdentifier,
                name: name,
                bundleIdentifier: bundleID,
                icon: icon,
                bundleURL: app.bundleURL,
                activationPolicy: app.activationPolicy
            )

            if app.activationPolicy == .regular {
                regularList.append(item)
            } else if app.activationPolicy == .accessory {
                // Filter out critical core system processes that should never be shown or touched
                if !isCoreSystemAccessory(bundleID: bundleID, name: name, bundleURL: app.bundleURL) {
                    accessoryList.append(item)
                }
            }
        }

        regularList.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        accessoryList.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        if Thread.isMainThread {
            self.regularApps = regularList
            self.accessoryApps = accessoryList
        } else {
            DispatchQueue.main.sync {
                self.regularApps = regularList
                self.accessoryApps = accessoryList
            }
        }
    }

    private func isCoreSystemAccessory(bundleID: String, name: String, bundleURL: URL?) -> Bool {
        // Protect any binary located in /System or /usr
        if let path = bundleURL?.path {
            if path.hasPrefix("/System") || path.hasPrefix("/usr") {
                return true
            }
        }

        let criticalIDs: Set<String> = [
            "com.apple.loginwindow",
            "com.apple.coreservices.uiagent",
            "com.apple.dock",
            "com.apple.talagent",
            "com.apple.systemuiserver",
            "com.apple.WindowManager",
            "com.apple.AccessibilityUIServer",
            "com.apple.controlcenter",
            "com.apple.wallpaper.agent",
            "com.apple.notificationcenterui",
            "com.apple.Spotlight"
        ]
        return criticalIDs.contains(bundleID) || name.contains("UIServer") || name.contains("WindowManager")
    }

    /// Returns list of apps currently eligible to be closed (not whitelisted)
    public var closableRegularApps: [AppItem] {
        let settings = SettingsManager.shared
        return regularApps.filter { !settings.isWhitelisted(bundleIdentifier: $0.bundleIdentifier) }
    }

    /// Quits all eligible applications with single click
    /// - Parameters:
    ///   - force: If true, uses forceTerminate() (SIGKILL); otherwise graceful terminate()
    ///   - alsoKeep: Extra bundle IDs to leave running (a Quit-All profile), on top of the protected apps.
    ///   - completion: Callback with count of quit apps
    public func quitAll(force: Bool = false, alsoKeep: Set<String> = [], completion: ((Int, [String]) -> Void)? = nil) {
        guard !isQuitting else { return }
        isQuitting = true
        pendingSavePromptApps.removeAll()

        refreshApps()

        let settings = SettingsManager.shared
        var targets = closableRegularApps

        if settings.closeAccessoryApps {
            let closableAccessory = accessoryApps.filter { !settings.isWhitelisted(bundleIdentifier: $0.bundleIdentifier) }
            targets.append(contentsOf: closableAccessory)
        }
        if !alsoKeep.isEmpty {
            targets.removeAll { alsoKeep.contains($0.bundleIdentifier) }
        }

        guard !targets.isEmpty else {
            isQuitting = false
            completion?(0, [])
            return
        }

        // Record for Undo/Reopen capability
        let records = targets.map {
            ClosedAppRecord(name: $0.name, bundleIdentifier: $0.bundleIdentifier, bundleURL: $0.bundleURL)
        }
        self.lastQuitApps = records
        self.lastQuitCount = targets.count
        saveLastQuitApps(records)

        let runningApps = workspace.runningApplications
        let targetPIDs = Set(targets.map { $0.id })
        let appsToTerminate = runningApps.filter { targetPIDs.contains($0.processIdentifier) }

        // Play feedback sound
        if settings.playSound {
            NSSound(named: "Blow")?.play()
        }

        // Show floating HUD feedback if enabled
        if settings.showHUD {
            DispatchQueue.main.async {
                HUDController.shared.show(message: "Closing \(targets.count) \(targets.count == 1 ? "app" : "apps")...", icon: "xmark.circle.fill")
            }
        }

        // Execute multi-stage robust termination
        DispatchQueue.global(qos: .userInitiated).async {
            let targetPIDs = Set(appsToTerminate.map { $0.processIdentifier })

            // Stage 1: Initial termination request
            for app in appsToTerminate {
                if force {
                    app.forceTerminate()
                } else {
                    app.terminate()
                }
            }

            // Stage 2: Dynamic polling (every 100 ms). With escalation on, apps get 10 s before being forced,
            // so someone answering a "Save changes?" dialog has time; without it, we only wait 2 s and then
            // report the apps still open as "waiting for unsaved changes" — they are never killed.
            let escalate = force || settings.escalateToForceQuit
            let maxPollingSteps = (escalate && !force) ? 100 : 20
            var remainingPIDs = targetPIDs
            for _ in 0..<maxPollingSteps {
                let currentRunning = Set(self.workspace.runningApplications.filter { !$0.isTerminated }.map { $0.processIdentifier })
                remainingPIDs = remainingPIDs.intersection(currentRunning)
                if remainingPIDs.isEmpty {
                    break
                }
                Thread.sleep(forTimeInterval: 0.1)
            }

            // Stage 3 & 4: If stubborn apps remain and escalation or force is enabled
            if !remainingPIDs.isEmpty && escalate {
                // Try SIGTERM first on active apps that ignore AppleEvents (Electron/Qt/Telegram/cross-platform)
                let activeAppsToSignal = self.workspace.runningApplications.filter { remainingPIDs.contains($0.processIdentifier) && !$0.isTerminated }
                for app in activeAppsToSignal {
                    kill(app.processIdentifier, SIGTERM)
                }

                // Poll for 500ms
                for _ in 0..<5 {
                    let currentRunning = Set(self.workspace.runningApplications.filter { !$0.isTerminated }.map { $0.processIdentifier })
                    remainingPIDs = remainingPIDs.intersection(currentRunning)
                    if remainingPIDs.isEmpty {
                        break
                    }
                    Thread.sleep(forTimeInterval: 0.1)
                }

                // Final escalation: SIGKILL / forceTerminate for hung or refusing apps
                if !remainingPIDs.isEmpty {
                    let appsToForceKill = self.workspace.runningApplications.filter { remainingPIDs.contains($0.processIdentifier) && !$0.isTerminated }
                    for app in appsToForceKill {
                        app.forceTerminate()
                        kill(app.processIdentifier, SIGKILL)
                    }
                    Thread.sleep(forTimeInterval: 0.2)
                }
            }

            // Final state evaluation
            let stillRunning = self.workspace.runningApplications
            let stillRunningPIDs = Set(stillRunning.filter { !$0.isTerminated }.map { $0.processIdentifier })
            var unclosedNames: [String] = []

            for target in targets {
                if stillRunningPIDs.contains(target.id) {
                    unclosedNames.append(target.name)
                }
            }

            let closedCount = targets.count - unclosedNames.count

            DispatchQueue.main.async {
                self.isQuitting = false
                self.pendingSavePromptApps = unclosedNames
                self.refreshApps()

                if settings.showHUD {
                    if unclosedNames.isEmpty {
                        HUDController.shared.show(message: "Closed \(closedCount) \(closedCount == 1 ? "app" : "apps")", icon: "checkmark.circle.fill")
                    } else {
                        HUDController.shared.show(message: "Closed \(closedCount) apps (\(unclosedNames.count) pending save)", icon: "exclamationmark.triangle.fill")
                    }
                }

                completion?(closedCount, unclosedNames)
            }
        }
    }

    /// Re-launches all applications that were terminated during the last quit session
    public func undoLastQuit(completion: ((Int) -> Void)? = nil) {
        guard !lastQuitApps.isEmpty else {
            completion?(0)
            return
        }

        let records = lastQuitApps
        lastQuitApps.removeAll()
        saveLastQuitApps([])

        DispatchQueue.global(qos: .userInitiated).async {
            let group = DispatchGroup()
            for record in records {
                let appURL = record.bundleURL ?? self.workspace.urlForApplication(withBundleIdentifier: record.bundleIdentifier)
                if let url = appURL {
                    group.enter()
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = false
                    self.workspace.openApplication(at: url, configuration: config) { _, _ in
                        group.leave()
                    }
                }
            }
            _ = group.wait(timeout: .now() + 3.0)

            DispatchQueue.main.async {
                if SettingsManager.shared.showHUD {
                    HUDController.shared.show(message: "Reopening \(records.count) \(records.count == 1 ? "app" : "apps")...", icon: "arrow.counterclockwise.circle.fill")
                }
                self.refreshApps()
                completion?(records.count)
            }
        }
    }

    /// Terminate a single application
    public func quitApp(_ item: AppItem, force: Bool = false) {
        let running = workspace.runningApplications.first { $0.processIdentifier == item.id }
        guard let target = running else { return }
        if force {
            target.forceTerminate()
            kill(target.processIdentifier, SIGKILL)
        } else {
            target.terminate()
            if SettingsManager.shared.escalateToForceQuit {
                // Same 10-second grace as Quit All, so a Save dialog can be answered first.
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 10) {
                    if !target.isTerminated {
                        kill(target.processIdentifier, SIGTERM)
                        Thread.sleep(forTimeInterval: 0.4)
                        if !target.isTerminated {
                            target.forceTerminate()
                            kill(target.processIdentifier, SIGKILL)
                        }
                        DispatchQueue.main.async {
                            self.refreshApps()
                        }
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.refreshApps()
        }
    }
}
