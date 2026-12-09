import Foundation

/// The System Junk module: caches, logs, crash reports, Trash, Downloads clutter, Mail attachments, iOS files.
public enum SystemJunkRules {
    public static var all: [CleanupRule] {
        [UserCachesRule(), LogsRule(), CrashReportsRule(), InstallersRule(), OldDownloadsRule(),
         MailDownloadsRule(), IOSUpdatesRule(), IOSBackupsRule(), TrashRule()]
    }

    /// Cache folders that belong to the Developer Cleanup module, so they aren't listed twice.
    public static let developerCacheNames: Set<String> = [
        "Homebrew", "pip", "Yarn", "go-build", "CocoaPods", "org.swift.swiftpm", "deno", "pnpm", "node-gyp",
        "com.apple.dt.Xcode"
    ]

    /// Never touched: our own cache and caches macOS needs for the current login session.
    public static let protectedCacheNames: Set<String> = [
        "com.noteskart.MacCare", "com.apple.nsurlsessiond", "CloudKit", "com.apple.Safari.SafeBrowsing",
        "com.apple.HomeKit", "com.apple.ap.adprivacyd", "FamilyCircle", "com.apple.containermanagerd"
    ]

    static let genericBundleComponents: Set<String> = ["com", "org", "net", "io", "app", "co", "de", "apple", "www"]

    /// True if a cache folder name looks like it belongs to a running app (exact bundle ID, prefix, or vendor name).
    static func belongsToRunningApp(_ name: String, running: Set<String>) -> Bool {
        let lower = name.lowercased()
        for id in running {
            let lid = id.lowercased()
            if lower == lid || lower.hasPrefix(lid + ".") { return true }
            // "com.google" belongs to "com.google.Chrome", but a bare "com" belongs to nothing.
            if lower.contains("."), lid.hasPrefix(lower + ".") { return true }
            let components = lid.split(separator: ".").map(String.init).filter { !genericBundleComponents.contains($0) }
            if components.contains(lower) { return true }
        }
        return false
    }

    static func unreadableNote(_ dir: URL) -> String? {
        ScanHelpers.exists(dir) && ScanHelpers.children(of: dir) == nil
            ? "MacCare can't read this location. Grant Full Disk Access to include it." : nil
    }
}

public struct UserCachesRule: CleanupRule {
    public let id = "userCaches"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Library/Caches")
        var category = CleanupCategory(
            id: id, title: "User Cache Files", explanation: "Temporary files apps keep to load faster. Apps rebuild them as needed. Caches of apps that are running right now are listed but not pre-selected.",
            symbol: "internaldrive", group: .systemJunk, roots: [dir], allowsPermanentDelete: true)
        let children = (ScanHelpers.children(of: dir) ?? []).filter {
            !SystemJunkRules.developerCacheNames.contains($0.lastPathComponent)
                && !SystemJunkRules.protectedCacheNames.contains($0.lastPathComponent)
        }
        category.items = await ScanHelpers.items(
            for: children,
            detail: { context.isInUse($0.lastPathComponent) ? "App is running — quit it to clean this" : "" },
            selected: { url, _ in !context.isInUse(url.lastPathComponent) },
            inUse: { context.isInUse($0.lastPathComponent) })
        category.note = SystemJunkRules.unreadableNote(dir)
        return category
    }
}

public struct LogsRule: CleanupRule {
    public let id = "userLogs"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Library/Logs")
        var category = CleanupCategory(
            id: id, title: "Log Files", explanation: "Diagnostic logs written by apps. Useful only when troubleshooting. Logs of running apps aren't pre-selected.",
            symbol: "doc.text", group: .systemJunk, roots: [dir], allowsPermanentDelete: true)
        let children = (ScanHelpers.children(of: dir) ?? []).filter {
            !["MacCare", "MacAssistant", "DiagnosticReports"].contains($0.lastPathComponent)
        }
        category.items = await ScanHelpers.items(
            for: children,
            detail: { context.isInUse($0.lastPathComponent) ? "App is running — quit it to clean this" : "" },
            selected: { url, _ in !context.isInUse(url.lastPathComponent) },
            inUse: { context.isInUse($0.lastPathComponent) })
        return category
    }
}

public struct CrashReportsRule: CleanupRule {
    public let id = "crashReports"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Library/Logs/DiagnosticReports")
        var category = CleanupCategory(
            id: id, title: "Crash Reports", explanation: "Reports saved when an app crashed. Reports from the last 7 days are kept unselected in case you want to send them to a developer.",
            symbol: "exclamationmark.bubble", group: .systemJunk, roots: [dir], allowsPermanentDelete: true)
        category.items = await ScanHelpers.items(for: ScanHelpers.children(of: dir) ?? [], selected: { _, modified in
            (ScanHelpers.daysAgo(modified, now: context.now) ?? 0) >= 7
        })
        return category
    }
}

public struct InstallersRule: CleanupRule {
    public let id = "installers"
    public static let extensions: Set<String> = ["dmg", "pkg", "mpkg", "xip", "ipsw"]
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Downloads")
        var category = CleanupCategory(
            id: id, title: "Installers in Downloads", explanation: "Disk images and installer packages you've already used. Ones older than 14 days are pre-selected.",
            symbol: "shippingbox", group: .systemJunk, roots: [dir])
        let installers = (ScanHelpers.children(of: dir) ?? []).filter { InstallersRule.extensions.contains($0.pathExtension.lowercased()) }
        category.items = await ScanHelpers.items(for: installers, detail: { url in
            ScanHelpers.daysAgo(ScanHelpers.modificationDate(url), now: context.now).map { "\($0) days old" } ?? ""
        }, selected: { _, modified in
            (ScanHelpers.daysAgo(modified, now: context.now) ?? 0) >= 14
        })
        category.note = SystemJunkRules.unreadableNote(dir)
        return category
    }
}

public struct OldDownloadsRule: CleanupRule {
    public let id = "oldDownloads"
    public let minimumDays: Int
    public init(minimumDays: Int = 90) { self.minimumDays = minimumDays }

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Downloads")
        var category = CleanupCategory(
            id: id, title: "Old Downloads", explanation: "Files in Downloads you haven't opened or changed in \(minimumDays)+ days. Nothing is pre-selected — review before removing.",
            symbol: "arrow.down.circle", group: .systemJunk, roots: [dir])
        let old = (ScanHelpers.children(of: dir) ?? []).filter { url in
            !InstallersRule.extensions.contains(url.pathExtension.lowercased())
                && (ScanHelpers.daysAgo(Self.lastUsed(url), now: context.now) ?? 0) >= minimumDays
        }
        category.items = await ScanHelpers.items(for: old, detail: { url in
            ScanHelpers.daysAgo(Self.lastUsed(url), now: context.now).map { "Last used \($0) days ago" } ?? ""
        }, selected: { _, _ in false })
        return category
    }

    /// Latest of Spotlight's "last opened" date and the modification date.
    static func lastUsed(_ url: URL) -> Date? {
        let modified = ScanHelpers.modificationDate(url)
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
              let used = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date else { return modified }
        return max(used, modified ?? used)
    }
}

public struct MailDownloadsRule: CleanupRule {
    public let id = "mailDownloads"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Library/Containers/com.apple.mail/Data/Library/Mail Downloads")
        var category = CleanupCategory(
            id: id, title: "Mail Attachments Cache", explanation: "Copies of attachments you opened in Mail. The originals stay in your mailbox.",
            symbol: "paperclip", group: .systemJunk, roots: [dir], allowsPermanentDelete: true)
        category.items = await ScanHelpers.items(for: ScanHelpers.children(of: dir) ?? [])
        category.note = SystemJunkRules.unreadableNote(dir)
        return category
    }
}

public struct IOSUpdatesRule: CleanupRule {
    public let id = "iosUpdates"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dirs = ["Library/iTunes/iPhone Software Updates", "Library/iTunes/iPad Software Updates", "Library/iTunes/iPod Software Updates"]
            .map(context.path)
        var category = CleanupCategory(
            id: id, title: "iOS Software Updates", explanation: "Firmware (.ipsw) files downloaded when you updated or restored an iPhone or iPad.",
            symbol: "iphone", group: .systemJunk, roots: dirs, allowsPermanentDelete: true)
        let files = dirs.flatMap { ScanHelpers.children(of: $0) ?? [] }
        category.items = await ScanHelpers.items(for: files)
        return category
    }
}

public struct IOSBackupsRule: CleanupRule {
    public let id = "iosBackups"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Library/Application Support/MobileSync/Backup")
        var category = CleanupCategory(
            id: id, title: "iPhone & iPad Backups", explanation: "Local device backups made by Finder. Not pre-selected: only remove backups of devices you no longer need to restore.",
            symbol: "externaldrive.badge.timemachine", group: .systemJunk, roots: [dir])
        category.items = await ScanHelpers.items(for: ScanHelpers.children(of: dir) ?? [], title: { url in
            Self.deviceName(url) ?? url.lastPathComponent
        }, detail: { url in
            ScanHelpers.modificationDate(url).map { "Backed up " + DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .none) } ?? ""
        }, selected: { _, _ in false })
        category.note = SystemJunkRules.unreadableNote(dir)
        return category
    }

    static func deviceName(_ backup: URL) -> String? {
        guard let dict = NSDictionary(contentsOf: backup.appendingPathComponent("Info.plist")) else { return nil }
        return dict["Device Name"] as? String ?? dict["Display Name"] as? String
    }
}

public struct TrashRule: CleanupRule {
    public let id = "trash"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path(".Trash")
        var category = CleanupCategory(
            id: id, title: "Trash", explanation: "Items already in your Trash. Emptying it deletes them permanently.",
            symbol: "trash", group: .systemJunk, roots: [dir], allowsPermanentDelete: true, alwaysPermanent: true)
        category.items = await ScanHelpers.items(for: ScanHelpers.children(of: dir) ?? [], selected: { _, _ in false })
        category.note = SystemJunkRules.unreadableNote(dir)
        return category
    }
}
