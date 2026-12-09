import Foundation

public struct InstalledApp: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let bundleID: String
    public let version: String
    public let isAppStore: Bool
    public let isApple: Bool
    public var size: Int64?
    public var lastUsed: Date?

    public enum Source: String, Sendable { case appStore = "App Store", apple = "Apple", other = "Other" }
    public var source: Source { isApple ? .apple : (isAppStore ? .appStore : .other) }
}

public enum InstalledApps {
    public static func defaultFolders(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")]
    }

    /// Finds .app bundles in the folders and one level of sub-folders (e.g. /Applications/Utilities-style groups).
    public static func scan(folders: [URL]) -> [InstalledApp] {
        var seen = Set<String>()
        var apps: [InstalledApp] = []
        func visit(_ dir: URL, depth: Int) {
            guard let children = ScanHelpers.children(of: dir) else { return }
            for child in children {
                if child.pathExtension == "app" {
                    if let app = read(child), seen.insert(app.url.path).inserted { apps.append(app) }
                } else if depth == 0, ScanHelpers.isDirectory(child), (try? child.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true {
                    visit(child, depth: 1)
                }
            }
        }
        folders.forEach { visit($0, depth: 0) }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func read(_ url: URL) -> InstalledApp? {
        guard let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let bundleID = info["CFBundleIdentifier"] as? String else { return nil }
        let name = (info["CFBundleDisplayName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (info["CFBundleName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? url.deletingPathExtension().lastPathComponent
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        let isAppStore = ScanHelpers.exists(url.appendingPathComponent("Contents/_MASReceipt"))
        return InstalledApp(url: url, name: name, bundleID: bundleID, version: version,
                            isAppStore: isAppStore, isApple: bundleID.hasPrefix("com.apple."))
    }

    public static func lastUsed(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}

/// A support file left behind by an app.
public struct Leftover: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let kind: String
    public let size: Int64
    /// Matched by bundle ID (confident) vs only by app name (shown unselected).
    public let confident: Bool
}

public enum LeftoverFinder {
    /// Library folders searched, relative to home, with a label for the UI.
    public static let locations: [(String, String)] = [
        ("Library/Application Support", "Application Support"),
        ("Library/Caches", "Caches"),
        ("Library/Preferences", "Preferences"),
        ("Library/Containers", "Container"),
        ("Library/Group Containers", "Group Container"),
        ("Library/Saved Application State", "Saved State"),
        ("Library/Logs", "Logs"),
        ("Library/HTTPStorages", "Web Storage"),
        ("Library/WebKit", "WebKit Data"),
        ("Library/Cookies", "Cookies"),
        ("Library/LaunchAgents", "Launch Agent"),
        ("Library/Application Scripts", "Scripts")
    ]

    public static func roots(home: URL) -> [URL] {
        locations.map { home.appendingPathComponent($0.0) }
    }

    /// Names too generic to match on their own (an app called "Notes" must not claim a "Notes" folder of another app).
    static let genericNames: Set<String> = ["notes", "music", "mail", "photos", "app", "helper", "update", "updater", "tools", "data", "cache", "logs", "google", "microsoft", "apple"]

    /// - Parameter otherInstalledIDs: bundle IDs of the other installed apps. Files that belong to one of them
    ///   (e.g. com.google.Chrome.canary when uninstalling com.google.Chrome) are never matched.
    public static func find(bundleID: String, appName: String, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            otherInstalledIDs: Set<String> = []) async -> [Leftover] {
        let id = bundleID.lowercased()
        let others = otherInstalledIDs.map { $0.lowercased() }.filter { $0 != id }
        func belongsToOtherApp(_ entry: String) -> Bool {
            let stem = strippedName(entry)
            return others.contains { other in stem == other || stem.hasPrefix(other + ".") || entry.hasSuffix("." + other) }
        }
        let name = appName.lowercased()
        let nameUsable = name.count >= 4 && !genericNames.contains(name)
        var matches: [(URL, String, Bool)] = []

        for (relative, label) in locations {
            let dir = home.appendingPathComponent(relative)
            for child in ScanHelpers.children(of: dir) ?? [] {
                let entry = child.lastPathComponent.lowercased()
                let stem = (entry as NSString).deletingPathExtension
                // Note: don't strip "extensions" before comparing — "com.example.editor" has none.
                if belongsToOtherApp(entry) { continue }
                if entry == id || entry.hasPrefix(id + ".") || entry.hasSuffix("." + id) {
                    matches.append((child, label, true))
                } else if relative.hasSuffix("LaunchAgents"), entry.hasSuffix(".plist"), plistMentions(child, bundleID: bundleID) {
                    matches.append((child, label, true))
                } else if nameUsable, (stem == name), !relative.hasSuffix("Preferences") {
                    matches.append((child, label, false))
                }
            }
        }
        let sizes = await ScanHelpers.sizes(of: matches.map(\.0))
        return matches.map { Leftover(url: $0.0, kind: $0.1, size: sizes[$0.0] ?? 0, confident: $0.2) }
            .sorted { $0.size > $1.size }
    }

    /// Name without the file extensions macOS adds to per-app files.
    static func strippedName(_ entry: String) -> String {
        for ext in [".plist", ".savedstate", ".binarycookies"] where entry.hasSuffix(ext) {
            return String(entry.dropLast(ext.count))
        }
        return entry
    }

    static func plistMentions(_ plist: URL, bundleID: String) -> Bool {
        guard let dict = NSDictionary(contentsOf: plist) else { return false }
        let label = dict["Label"] as? String ?? ""
        let program = (dict["Program"] as? String) ?? ((dict["ProgramArguments"] as? [String])?.first ?? "")
        return label.lowercased().hasPrefix(bundleID.lowercased()) || program.contains("/\(bundleID)")
    }

    /// Bundle-ID-named support folders whose app is no longer installed.
    /// `isInstalled` is injectable for tests; the app passes a LaunchServices lookup.
    public static func orphans(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                               installedBundleIDs: Set<String>,
                               isInstalled: (String) -> Bool) async -> [Leftover] {
        let installed = installedBundleIDs.map { $0.lowercased() }
        let searched: Set<String> = ["Library/Application Support", "Library/Caches", "Library/Preferences", "Library/Containers", "Library/Saved Application State", "Library/HTTPStorages", "Library/WebKit"]
        var matches: [(URL, String)] = []
        for (relative, label) in locations where searched.contains(relative) {
            for child in ScanHelpers.children(of: home.appendingPathComponent(relative)) ?? [] {
                var stem = child.lastPathComponent
                for ext in [".plist", ".savedState", ".binarycookies"] where stem.hasSuffix(ext) {
                    stem = String(stem.dropLast(ext.count))
                }
                guard looksLikeBundleID(stem) else { continue }
                let lower = stem.lowercased()
                if lower.hasPrefix("com.apple.") || lower.hasPrefix("group.") || lower.hasPrefix("com.noteskart.maccare") { continue }
                // An installed app owns it if the IDs are equal or one is a prefix of the other (helpers, extensions).
                if installed.contains(where: { lower == $0 || lower.hasPrefix($0 + ".") || $0.hasPrefix(lower + ".") }) { continue }
                if isInstalled(stem) { continue }
                matches.append((child, label))
            }
        }
        let sizes = await ScanHelpers.sizes(of: matches.map(\.0))
        return matches.map { Leftover(url: $0.0, kind: $0.1, size: sizes[$0.0] ?? 0, confident: true) }
            .sorted { $0.size > $1.size }
    }

    /// Reverse-DNS with at least three parts, e.g. com.vendor.App.
    static func looksLikeBundleID(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.allSatisfy({ !$0.isEmpty }) else { return false }
        let tlds: Set<String> = ["com", "org", "net", "io", "de", "co", "us", "uk", "fr", "jp", "app", "dev", "me", "ru", "cn", "ch"]
        return tlds.contains(parts[0].lowercased()) && !name.contains(" ")
    }
}
