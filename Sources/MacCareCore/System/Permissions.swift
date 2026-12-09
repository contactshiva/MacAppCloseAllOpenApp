import Foundation

public enum Permissions {
    /// Files only readable with Full Disk Access. If any of them exists and can be opened, FDA is granted.
    /// If none exist (e.g. Safari never used), we fall back to listing a TCC-protected folder.
    public static func hasFullDiskAccess(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let probes = [
            "Library/Safari/Bookmarks.plist",
            "Library/Safari/CloudTabs.db",
            "Library/Application Support/com.apple.TCC/TCC.db"
        ].map { home.appendingPathComponent($0) }

        for probe in probes where FileManager.default.fileExists(atPath: probe.path) {
            if let handle = try? FileHandle(forReadingFrom: probe) {
                try? handle.close()
                return true
            }
            return false
        }
        let protectedDir = home.appendingPathComponent("Library/Containers/com.apple.stocks")
        if FileManager.default.fileExists(atPath: protectedDir.path) {
            return (try? FileManager.default.contentsOfDirectory(atPath: protectedDir.path)) != nil
        }
        return false
    }

    /// Deep link to System Settings → Privacy & Security → Full Disk Access.
    public static let fullDiskAccessSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
    /// Deep link to System Settings → General → Login Items.
    public static let loginItemsSettingsURL = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!
}
