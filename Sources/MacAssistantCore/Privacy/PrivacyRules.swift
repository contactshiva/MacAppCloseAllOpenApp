import Foundation

/// Privacy cleanup: browsing history and cookies, recent-items lists, download history.
/// Browser data is only offered while that browser is closed — deleting a live database corrupts it.
public enum PrivacyRules {
    public static var all: [CleanupRule] {
        var rules: [CleanupRule] = ChromiumBrowser.known.map { ChromiumHistoryRule(browser: $0) }
        rules += [SafariHistoryRule(), FirefoxHistoryRule(), RecentItemsRule(), DownloadHistoryRule()]
        return rules
    }
}

public struct ChromiumBrowser: Sendable {
    public let name: String
    public let bundleIDs: [String]
    /// Profile root relative to home.
    public let dataPath: String

    public static let known: [ChromiumBrowser] = [
        ChromiumBrowser(name: "Google Chrome", bundleIDs: ["com.google.Chrome"], dataPath: "Library/Application Support/Google/Chrome"),
        ChromiumBrowser(name: "Microsoft Edge", bundleIDs: ["com.microsoft.edgemac"], dataPath: "Library/Application Support/Microsoft Edge"),
        ChromiumBrowser(name: "Brave", bundleIDs: ["com.brave.Browser"], dataPath: "Library/Application Support/BraveSoftware/Brave-Browser"),
        ChromiumBrowser(name: "Arc", bundleIDs: ["company.thebrowser.Browser"], dataPath: "Library/Application Support/Arc/User Data"),
        ChromiumBrowser(name: "Vivaldi", bundleIDs: ["com.vivaldi.Vivaldi"], dataPath: "Library/Application Support/Vivaldi"),
        ChromiumBrowser(name: "Opera", bundleIDs: ["com.operasoftware.Opera"], dataPath: "Library/Application Support/com.operasoftware.Opera")
    ]
}

enum PrivacyHelpers {
    static func browserRunningNote(_ name: String, _ ids: [String], _ context: CleanupContext) -> String? {
        ids.contains(where: context.runningBundleIDs.contains)
            ? "Quit \(name) to clean its history and cookies (they can't be removed safely while it's open)." : nil
    }

    /// Files plus their SQLite side files (-journal, -wal, -shm).
    static func withSideFiles(_ url: URL) -> [URL] {
        [url] + ["-journal", "-wal", "-shm"].map { URL(fileURLWithPath: url.path + $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// One item per database file plus one per SQLite side file, so nothing half-deleted stays behind.
    static func items(_ files: [(URL, String, String)]) -> [CleanupItem] {
        files.flatMap { url, title, detail -> [CleanupItem] in
            guard FileManager.default.fileExists(atPath: url.path) else { return [] }
            return withSideFiles(url).map { file in
                let suffix = file == url ? "" : " (" + file.lastPathComponent.replacingOccurrences(of: url.lastPathComponent + "-", with: "") + ")"
                return CleanupItem(title: title + suffix, detail: detail, action: .remove(file),
                                   size: max(DiskUsage.allocatedSize(of: file), 1), selectedByDefault: false)
            }
        }
    }
}

public struct ChromiumHistoryRule: CleanupRule {
    public let browser: ChromiumBrowser
    public var id: String { "privacy." + browser.name }

    public init(browser: ChromiumBrowser) { self.browser = browser }

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let root = context.path(browser.dataPath)
        var category = CleanupCategory(
            id: id, title: browser.name, explanation: "Browsing history and cookies. Removing cookies signs you out of websites. Bookmarks, passwords and extensions are kept.",
            symbol: "globe", group: .privacy, roots: [root], allowsPermanentDelete: true)
        guard ScanHelpers.exists(root) else { return category }
        if let note = PrivacyHelpers.browserRunningNote(browser.name, browser.bundleIDs, context) {
            category.note = note
            return category
        }
        // Profiles are "Default", "Profile 1", …
        let profiles = (ScanHelpers.children(of: root) ?? []).filter {
            $0.lastPathComponent == "Default" || $0.lastPathComponent.hasPrefix("Profile ")
        }
        var files: [(URL, String, String)] = []
        for profile in profiles {
            let name = profile.lastPathComponent
            files.append((profile.appendingPathComponent("History"), "History", name))
            files.append((profile.appendingPathComponent("Cookies"), "Cookies", name))
            files.append((profile.appendingPathComponent("Network/Cookies"), "Cookies", name))
            files.append((profile.appendingPathComponent("Top Sites"), "Top Sites", name))
            files.append((profile.appendingPathComponent("Visited Links"), "Visited Links", name))
        }
        category.items = PrivacyHelpers.items(files)
        return category
    }
}

public struct SafariHistoryRule: CleanupRule {
    public let id = "privacy.safari"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let safari = context.path("Library/Safari")
        let cookies = context.path("Library/Containers/com.apple.Safari/Data/Library/Cookies")
        var category = CleanupCategory(
            id: id, title: "Safari", explanation: "Browsing history and cookies. For a complete clear (including iCloud-synced history) you can also use Safari → Clear History.",
            symbol: "safari", group: .privacy, roots: [safari, cookies], allowsPermanentDelete: true)
        if let note = PrivacyHelpers.browserRunningNote("Safari", ["com.apple.Safari"], context) {
            category.note = note
            return category
        }
        if ScanHelpers.exists(safari) && ScanHelpers.children(of: safari) == nil {
            category.note = "Mac Assistant can't read Safari's data. Grant Full Disk Access to include it."
            return category
        }
        category.items = PrivacyHelpers.items([
            (safari.appendingPathComponent("History.db"), "History", "Safari"),
            (cookies.appendingPathComponent("Cookies.binarycookies"), "Cookies", "Safari"),
            (safari.appendingPathComponent("RecentlyClosedTabs.plist"), "Recently Closed Tabs", "Safari")
        ])
        return category
    }
}

public struct FirefoxHistoryRule: CleanupRule {
    public let id = "privacy.firefox"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let root = context.path("Library/Application Support/Firefox/Profiles")
        var category = CleanupCategory(
            id: id, title: "Firefox", explanation: "Cookies and form history. Firefox keeps history and bookmarks in one file, so clear history from Firefox itself (Settings → Privacy).",
            symbol: "flame", group: .privacy, roots: [root], allowsPermanentDelete: true)
        guard ScanHelpers.exists(root) else { return category }
        if let note = PrivacyHelpers.browserRunningNote("Firefox", ["org.mozilla.firefox"], context) {
            category.note = note
            return category
        }
        var files: [(URL, String, String)] = []
        for profile in ScanHelpers.children(of: root) ?? [] where ScanHelpers.isDirectory(profile) {
            files.append((profile.appendingPathComponent("cookies.sqlite"), "Cookies", profile.lastPathComponent))
            files.append((profile.appendingPathComponent("formhistory.sqlite"), "Form History", profile.lastPathComponent))
        }
        category.items = PrivacyHelpers.items(files)
        return category
    }
}

public struct RecentItemsRule: CleanupRule {
    public let id = "privacy.recents"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Library/Application Support/com.apple.sharedfilelist")
        var category = CleanupCategory(
            id: id, title: "Recent Items", explanation: "The Apple menu's Recent Items lists and each app's \"Open Recent\" menu. Log out and back in for every app to notice.",
            symbol: "clock", group: .privacy, roots: [dir], allowsPermanentDelete: true)
        var files: [(URL, String, String)] = []
        for child in ScanHelpers.children(of: dir) ?? [] {
            let name = child.lastPathComponent
            // Per-app "Open Recent" lists live in a folder whose name also contains "RecentDocuments": check it first.
            if name == "com.apple.LSSharedFileList.ApplicationRecentDocuments" {
                for list in ScanHelpers.children(of: child) ?? [] {
                    let app = list.deletingPathExtension().lastPathComponent
                    files.append((list, "Open Recent: " + (app.split(separator: ".").last.map(String.init) ?? app), app))
                }
            } else if name.contains("RecentDocuments") || name.contains("RecentApplications") || name.contains("RecentServers") || name.contains("RecentHosts") {
                files.append((child, "Recent " + (name.contains("Documents") ? "Documents" : name.contains("Applications") ? "Applications" : "Servers"), name))
            }
        }
        category.items = PrivacyHelpers.items(files)
        if ScanHelpers.exists(dir) && ScanHelpers.children(of: dir) == nil {
            category.note = "Mac Assistant can't read this location. Grant Full Disk Access to include it."
        }
        return category
    }
}

public struct DownloadHistoryRule: CleanupRule {
    public let id = "privacy.downloads"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let file = context.path("Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2")
        let category = CleanupCategory(
            id: id, title: "Download History", explanation: "macOS keeps a log of every file you've ever downloaded (used for the \"downloaded from the Internet\" warning). Removing it doesn't affect the files.",
            symbol: "arrow.down.doc", group: .privacy, roots: [], exactPaths: [file], allowsPermanentDelete: true,
            items: PrivacyHelpers.items([(file, "Quarantine download log", "~/Library/Preferences")]))
        return category
    }
}

// MARK: - App permissions (read-only)

public struct AppPermission: Identifiable, Hashable, Sendable {
    public var id: String { service + "|" + client }
    public let service: String
    public let client: String
    public let allowed: Bool

    public var serviceName: String { AppPermissions.serviceNames[service] ?? service }
}

/// Reads which apps have camera, microphone, screen-recording… access from the TCC databases.
/// Needs Full Disk Access; without it `read()` returns nil and the UI offers the System Settings panes instead.
public enum AppPermissions {
    public static let serviceNames: [String: String] = [
        "kTCCServiceCamera": "Camera",
        "kTCCServiceMicrophone": "Microphone",
        "kTCCServiceScreenCapture": "Screen Recording",
        "kTCCServiceAccessibility": "Accessibility",
        "kTCCServiceSystemPolicyAllFiles": "Full Disk Access",
        "kTCCServiceListenEvent": "Input Monitoring",
        "kTCCServiceAddressBook": "Contacts",
        "kTCCServiceCalendar": "Calendars",
        "kTCCServicePhotos": "Photos",
        "kTCCServiceLocation": "Location"
    ]

    public static let settingsURLs: [String: URL] = [
        "Camera": URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!,
        "Microphone": URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!,
        "Screen Recording": URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!,
        "Accessibility": URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!,
        "Full Disk Access": URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!,
        "Input Monitoring": URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
    ]

    /// Parses `sqlite3 -separator '|'` output of `SELECT service, client, auth_value FROM access`.
    public static func parse(_ output: String) -> [AppPermission] {
        output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3, serviceNames[parts[0]] != nil, let auth = Int(parts[2]) else { return nil }
            return AppPermission(service: parts[0], client: parts[1], allowed: auth == 2 || auth == 3)
        }
    }

    public static func read(home: URL = FileManager.default.homeDirectoryForCurrentUser) async -> [AppPermission]? {
        let databases = [home.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db").path,
                         "/Library/Application Support/com.apple.TCC/TCC.db"]
        var all: [AppPermission] = []
        var readAny = false
        for db in databases where FileManager.default.fileExists(atPath: db) {
            // -readonly: never modify the permission database.
            guard let result = try? await ProcessRunner.run("/usr/bin/sqlite3", ["-readonly", "-separator", "|", db,
                                                                                 "SELECT service, client, auth_value FROM access"], timeout: 10),
                  result.succeeded else { continue }
            readAny = true
            all += parse(result.stdout)
        }
        guard readAny else { return nil }
        return Array(Set(all)).filter(\.allowed).sorted { ($0.serviceName, $0.client) < ($1.serviceName, $1.client) }
    }
}
