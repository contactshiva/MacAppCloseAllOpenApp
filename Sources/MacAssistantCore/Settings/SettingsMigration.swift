import Foundation

/// One-time import of CloseAll (v1.x) preferences into Mac Assistant.
public enum SettingsMigration {
    public static let legacyDomain = "com.onkesh.CloseAll"
    public static let migratedFlagKey = "MacAssistant_MigratedFromCloseAll"

    /// Legacy key → new key. `CloseAll_DockActionInstantQuit` is intentionally NOT carried over:
    /// in Mac Assistant the Dock icon opens the main window unless the user opts back in.
    public static let keyMap: [String: String] = [
        "CloseAll_WhitelistedBundleIDs": SettingsManager.Keys.whitelistedBundleIDs,
        "CloseAll_PlaySound": SettingsManager.Keys.playSound,
        "CloseAll_ShowHUD": SettingsManager.Keys.showHUD,
        "CloseAll_CloseAccessoryApps": SettingsManager.Keys.closeAccessoryApps,
        "CloseAll_SingleClickMenuBarQuits": SettingsManager.Keys.singleClickMenuBarQuits,
        "CloseAll_EscalateToForceQuit": SettingsManager.Keys.escalateToForceQuit,
        "CloseAll_LastQuitApps": SettingsManager.Keys.lastQuitApps
    ]

    /// Copies legacy values that don't exist yet in `destination`. Runs once; returns the keys migrated.
    @discardableResult
    public static func migrateIfNeeded(from legacy: UserDefaults, to destination: UserDefaults) -> [String] {
        guard !destination.bool(forKey: migratedFlagKey) else { return [] }

        var migrated: [String] = []
        for (oldKey, newKey) in keyMap.sorted(by: { $0.key < $1.key }) {
            guard destination.object(forKey: newKey) == nil,
                  let value = legacy.object(forKey: oldKey) else { continue }
            destination.set(value, forKey: newKey)
            migrated.append(newKey)
        }
        destination.set(true, forKey: migratedFlagKey)
        return migrated
    }
}
