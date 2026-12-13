import Foundation
import Combine

public final class SettingsManager: ObservableObject {
    public static let shared = SettingsManager()

    private let defaults = UserDefaults.standard

    // Keys
    private let kWhitelistedBundleIDs = "CloseAll_WhitelistedBundleIDs"
    private let kPlaySound = "CloseAll_PlaySound"
    private let kShowHUD = "CloseAll_ShowHUD"
    private let kCloseAccessoryApps = "CloseAll_CloseAccessoryApps"
    private let kDockActionInstantQuit = "CloseAll_DockActionInstantQuit"
    private let kSingleClickMenuBarQuits = "CloseAll_SingleClickMenuBarQuits"
    private let kEscalateToForceQuit = "CloseAll_EscalateToForceQuit"

    // Default Whitelist: Only protect macOS desktop shell (Finder) by default so desktop icons don't glitch.
    public static let defaultWhitelistedIDs: Set<String> = [
        "com.apple.finder"
    ]

    @Published public var whitelistedBundleIDs: Set<String> {
        didSet {
            defaults.set(Array(whitelistedBundleIDs), forKey: kWhitelistedBundleIDs)
        }
    }

    @Published public var playSound: Bool {
        didSet {
            defaults.set(playSound, forKey: kPlaySound)
        }
    }

    @Published public var showHUD: Bool {
        didSet {
            defaults.set(showHUD, forKey: kShowHUD)
        }
    }

    @Published public var closeAccessoryApps: Bool {
        didSet {
            defaults.set(closeAccessoryApps, forKey: kCloseAccessoryApps)
        }
    }

    @Published public var dockActionInstantQuit: Bool {
        didSet {
            defaults.set(dockActionInstantQuit, forKey: kDockActionInstantQuit)
        }
    }

    @Published public var singleClickMenuBarQuits: Bool {
        didSet {
            defaults.set(singleClickMenuBarQuits, forKey: kSingleClickMenuBarQuits)
        }
    }

    @Published public var escalateToForceQuit: Bool {
        didSet {
            defaults.set(escalateToForceQuit, forKey: kEscalateToForceQuit)
        }
    }

    private init() {
        if let stored = defaults.stringArray(forKey: kWhitelistedBundleIDs) {
            var set = Set(stored)
            // Migrate: Clean up IDE / editor entries that were erroneously placed into default whitelist
            set.remove("com.google.antigravity-ide")
            set.remove("com.google.antigravity")
            set.remove("com.apple.Terminal")
            set.remove("com.googlecode.iterm2")
            self.whitelistedBundleIDs = set
            defaults.set(Array(set), forKey: kWhitelistedBundleIDs)
        } else {
            self.whitelistedBundleIDs = SettingsManager.defaultWhitelistedIDs
            defaults.set(Array(SettingsManager.defaultWhitelistedIDs), forKey: kWhitelistedBundleIDs)
        }

        self.playSound = defaults.object(forKey: kPlaySound) != nil ? defaults.bool(forKey: kPlaySound) : true
        self.showHUD = defaults.object(forKey: kShowHUD) != nil ? defaults.bool(forKey: kShowHUD) : true
        self.closeAccessoryApps = defaults.bool(forKey: kCloseAccessoryApps)
        self.dockActionInstantQuit = defaults.object(forKey: kDockActionInstantQuit) != nil ? defaults.bool(forKey: kDockActionInstantQuit) : true
        self.singleClickMenuBarQuits = defaults.bool(forKey: kSingleClickMenuBarQuits)
        // Off unless the user turns it on: an app that is still open is often showing a "Save changes?" box,
        // and killing it loses that work.
        self.escalateToForceQuit = defaults.bool(forKey: kEscalateToForceQuit)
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
