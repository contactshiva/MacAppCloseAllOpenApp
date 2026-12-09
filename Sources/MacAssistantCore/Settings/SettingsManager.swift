import Foundation
import Combine

public final class SettingsManager: ObservableObject {
    public static let shared = SettingsManager()

    private let defaults: UserDefaults

    // Keys
    public enum Keys {
        public static let whitelistedBundleIDs = "MacAssistant_WhitelistedBundleIDs"
        public static let playSound = "MacAssistant_PlaySound"
        public static let showHUD = "MacAssistant_ShowHUD"
        public static let closeAccessoryApps = "MacAssistant_CloseAccessoryApps"
        public static let dockActionInstantQuit = "MacAssistant_DockActionInstantQuit"
        public static let singleClickMenuBarQuits = "MacAssistant_SingleClickMenuBarQuits"
        public static let escalateToForceQuit = "MacAssistant_EscalateToForceQuit"
        public static let lastQuitApps = "MacAssistant_LastQuitApps"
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
    /// Off by default in Mac Assistant — the Dock icon opens the main window instead.
    @Published public var dockActionInstantQuit: Bool {
        didSet { defaults.set(dockActionInstantQuit, forKey: Keys.dockActionInstantQuit) }
    }

    @Published public var singleClickMenuBarQuits: Bool {
        didSet { defaults.set(singleClickMenuBarQuits, forKey: Keys.singleClickMenuBarQuits) }
    }

    @Published public var escalateToForceQuit: Bool {
        didSet { defaults.set(escalateToForceQuit, forKey: Keys.escalateToForceQuit) }
    }

    private convenience init() {
        let defaults = UserDefaults.standard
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
        self.escalateToForceQuit = defaults.object(forKey: Keys.escalateToForceQuit) as? Bool ?? true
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
