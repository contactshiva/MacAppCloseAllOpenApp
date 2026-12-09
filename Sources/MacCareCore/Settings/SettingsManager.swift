import Foundation
import Combine

public final class SettingsManager: ObservableObject {
    public static let shared = SettingsManager()

    private let defaults: UserDefaults

    // Keys
    public enum Keys {
        public static let whitelistedBundleIDs = "MacCare_WhitelistedBundleIDs"
        public static let playSound = "MacCare_PlaySound"
        public static let showHUD = "MacCare_ShowHUD"
        public static let closeAccessoryApps = "MacCare_CloseAccessoryApps"
        public static let dockActionInstantQuit = "MacCare_DockActionInstantQuit"
        public static let singleClickMenuBarQuits = "MacCare_SingleClickMenuBarQuits"
        public static let escalateToForceQuit = "MacCare_EscalateToForceQuit"
        public static let lastQuitApps = "MacCare_LastQuitApps"
        public static let projectFolders = "MacCare_ProjectFolders"
        public static let staleProjectDays = "MacCare_StaleProjectDays"
        public static let deleteCachesPermanently = "MacCare_DeleteCachesPermanently"
        public static let quitAllHotKeyEnabled = "MacCare_QuitAllHotKeyEnabled"
        public static let menuBarStats = "MacCare_MenuBarStats"
        public static let quitProfiles = "MacCare_QuitProfiles"
        public static let weeklyScan = "MacCare_WeeklyScan"
        public static let lowDiskAlert = "MacCare_LowDiskAlert"
        public static let lowDiskPercent = "MacCare_LowDiskPercent"
        public static let lastAutoScan = "MacCare_LastAutoScan"
        public static let lastLowDiskAlert = "MacCare_LastLowDiskAlert"
        public static let allowURLQuit = "MacCare_AllowURLQuit"
    }

    // Default Whitelist: Only protect macOS desktop shell (Finder) by default so desktop icons don't glitch.
    public static let defaultWhitelistedIDs: Set<String> = [
        "com.apple.finder"
    ]

    @Published public var whitelistedBundleIDs: Set<String> {
        didSet { defaults.set(Array(whitelistedBundleIDs), forKey: Keys.whitelistedBundleIDs) }
    }

    @Published public var playSound: Bool {
        didSet { defaults.set(playSound, forKey: Keys.playSound) }
    }

    @Published public var showHUD: Bool {
        didSet { defaults.set(showHUD, forKey: Keys.showHUD) }
    }

    @Published public var closeAccessoryApps: Bool {
        didSet { defaults.set(closeAccessoryApps, forKey: Keys.closeAccessoryApps) }
    }

    /// Classic CloseAll behaviour: launching / clicking the Dock icon instantly quits all apps.
    /// Off by default in MacCare — the Dock icon opens the main window instead.
    @Published public var dockActionInstantQuit: Bool {
        didSet { defaults.set(dockActionInstantQuit, forKey: Keys.dockActionInstantQuit) }
    }

    @Published public var singleClickMenuBarQuits: Bool {
        didSet { defaults.set(singleClickMenuBarQuits, forKey: Keys.singleClickMenuBarQuits) }
    }

    @Published public var escalateToForceQuit: Bool {
        didSet { defaults.set(escalateToForceQuit, forKey: Keys.escalateToForceQuit) }
    }

    /// Folders Developer Cleanup searches for node_modules, build, target… (absolute paths).
    @Published public var projectFolders: [String] {
        didSet { defaults.set(projectFolders, forKey: Keys.projectFolders) }
    }

    /// Project build folders untouched this many days are pre-selected.
    @Published public var staleProjectDays: Int {
        didSet { defaults.set(staleProjectDays, forKey: Keys.staleProjectDays) }
    }

    /// Delete caches, logs and build folders outright instead of moving them to the Trash.
    @Published public var deleteCachesPermanently: Bool {
        didSet { defaults.set(deleteCachesPermanently, forKey: Keys.deleteCachesPermanently) }
    }

    /// Global ⌃⌥⌘Q shortcut for Quit All. Off by default.
    @Published public var quitAllHotKeyEnabled: Bool {
        didSet { defaults.set(quitAllHotKeyEnabled, forKey: Keys.quitAllHotKeyEnabled) }
    }

    /// Show live CPU / memory next to the menu bar icon.
    @Published public var menuBarStats: Bool {
        didSet { defaults.set(menuBarStats, forKey: Keys.menuBarStats) }
    }

    /// Quit All profiles ("keep these open too").
    @Published public var quitProfiles: [QuitProfile] {
        didSet { defaults.set(try? JSONEncoder().encode(quitProfiles), forKey: Keys.quitProfiles) }
    }

    /// Run a read-only Smart Scan weekly and notify when there's a lot to clean.
    @Published public var weeklyScan: Bool {
        didSet { defaults.set(weeklyScan, forKey: Keys.weeklyScan) }
    }

    /// Notify when free space drops under `lowDiskPercent`.
    @Published public var lowDiskAlert: Bool {
        didSet { defaults.set(lowDiskAlert, forKey: Keys.lowDiskAlert) }
    }

    @Published public var lowDiskPercent: Int {
        didSet { defaults.set(lowDiskPercent, forKey: Keys.lowDiskPercent) }
    }

    /// Let maccare://quit-all links quit apps without asking first (for Shortcuts). Off by default.
    @Published public var allowURLQuit: Bool {
        didSet { defaults.set(allowURLQuit, forKey: Keys.allowURLQuit) }
    }

    public var lastAutoScan: Date? {
        get { defaults.object(forKey: Keys.lastAutoScan) as? Date }
        set { defaults.set(newValue, forKey: Keys.lastAutoScan) }
    }

    public var lastLowDiskAlert: Date? {
        get { defaults.object(forKey: Keys.lastLowDiskAlert) as? Date }
        set { defaults.set(newValue, forKey: Keys.lastLowDiskAlert) }
    }

    public func profile(named name: String) -> QuitProfile? {
        quitProfiles.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private convenience init() {
        let defaults = UserDefaults.standard
        // Newest name first, so its values win over older CloseAll ones.
        if let macAssistant = UserDefaults(suiteName: SettingsMigration.macAssistantDomain) {
            SettingsMigration.migrateFromMacAssistant(macAssistant, to: defaults)
        }
        if let legacy = UserDefaults(suiteName: SettingsMigration.legacyDomain) {
            SettingsMigration.migrateIfNeeded(from: legacy, to: defaults)
        }
        self.init(defaults: defaults)
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults

        if let stored = defaults.stringArray(forKey: Keys.whitelistedBundleIDs) {
            self.whitelistedBundleIDs = Set(stored)
        } else {
            self.whitelistedBundleIDs = SettingsManager.defaultWhitelistedIDs
            defaults.set(Array(SettingsManager.defaultWhitelistedIDs), forKey: Keys.whitelistedBundleIDs)
        }

        self.playSound = defaults.object(forKey: Keys.playSound) as? Bool ?? true
        self.showHUD = defaults.object(forKey: Keys.showHUD) as? Bool ?? true
        self.closeAccessoryApps = defaults.bool(forKey: Keys.closeAccessoryApps)
        self.dockActionInstantQuit = defaults.bool(forKey: Keys.dockActionInstantQuit)
        self.singleClickMenuBarQuits = defaults.bool(forKey: Keys.singleClickMenuBarQuits)
        // Off by default: forcing an app that is showing "Save changes?" loses the unsaved work.
        self.escalateToForceQuit = defaults.object(forKey: Keys.escalateToForceQuit) as? Bool ?? false
        self.projectFolders = defaults.stringArray(forKey: Keys.projectFolders) ?? SettingsManager.suggestedProjectFolders()
        self.staleProjectDays = defaults.object(forKey: Keys.staleProjectDays) as? Int ?? 30
        self.deleteCachesPermanently = defaults.bool(forKey: Keys.deleteCachesPermanently)
        self.quitAllHotKeyEnabled = defaults.bool(forKey: Keys.quitAllHotKeyEnabled)
        self.menuBarStats = defaults.bool(forKey: Keys.menuBarStats)
        self.quitProfiles = defaults.data(forKey: Keys.quitProfiles).flatMap { try? JSONDecoder().decode([QuitProfile].self, from: $0) } ?? []
        self.weeklyScan = defaults.object(forKey: Keys.weeklyScan) as? Bool ?? true
        self.lowDiskAlert = defaults.object(forKey: Keys.lowDiskAlert) as? Bool ?? true
        self.lowDiskPercent = defaults.object(forKey: Keys.lowDiskPercent) as? Int ?? 10
        self.allowURLQuit = defaults.bool(forKey: Keys.allowURLQuit)
    }

    /// Common places developers keep code, if they exist.
    public static func suggestedProjectFolders(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String] {
        ["Developer", "Projects", "Code", "code", "dev", "src", "repos", "GitHub", "workspace"]
            .map { home.appendingPathComponent($0).path }
            .filter { FileManager.default.fileExists(atPath: $0) }
    }

    public func isWhitelisted(bundleIdentifier: String?) -> Bool {
        guard let id = bundleIdentifier, !id.isEmpty else { return false }
        return whitelistedBundleIDs.contains(id)
    }

    public func toggleWhitelist(bundleIdentifier: String) {
        if whitelistedBundleIDs.contains(bundleIdentifier) {
            whitelistedBundleIDs.remove(bundleIdentifier)
        } else {
            whitelistedBundleIDs.insert(bundleIdentifier)
        }
    }

    public func resetWhitelistToDefaults() {
        whitelistedBundleIDs = SettingsManager.defaultWhitelistedIDs
    }
}
