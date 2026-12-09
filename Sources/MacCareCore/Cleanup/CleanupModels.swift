import Foundation

/// A shell-free command a cleanup item can run instead of deleting files (e.g. `xcrun simctl delete unavailable`).
public struct CleanupCommand: Hashable, Sendable {
    public let executable: String
    public let arguments: [String]
    public let timeout: TimeInterval

    public init(_ executable: String, _ arguments: [String], timeout: TimeInterval = 300) {
        self.executable = executable
        self.arguments = arguments
        self.timeout = timeout
    }

    public var displayString: String { ([executable] + arguments).joined(separator: " ") }
}

public enum CleanupAction: Hashable, Sendable {
    /// Move the file or folder to the Trash (or delete it permanently when the user opts in and the category allows it).
    case remove(URL)
    /// Run a tool that does the cleanup itself.
    case command(CleanupCommand)
}

public struct CleanupItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let action: CleanupAction
    /// Bytes reclaimed; nil when unknown (commands).
    public let size: Int64?
    public let lastModified: Date?
    /// Pre-checked in the review list.
    public let selectedByDefault: Bool
    /// Belongs to an app that is running right now. Such items are never removed, even if the user ticks them.
    public let inUse: Bool

    public init(title: String, detail: String = "", action: CleanupAction, size: Int64?, lastModified: Date? = nil,
                selectedByDefault: Bool = true, inUse: Bool = false) {
        switch action {
        case .remove(let url): self.id = url.path
        case .command(let cmd): self.id = "cmd:" + cmd.displayString
        }
        self.title = title
        self.detail = detail
        self.action = action
        self.size = size
        self.lastModified = lastModified
        self.selectedByDefault = selectedByDefault && !inUse
        self.inUse = inUse
    }

    public var url: URL? {
        if case .remove(let url) = action { return url }
        return nil
    }
}

public enum CleanupGroup: String, CaseIterable, Sendable {
    case systemJunk
    case developer
    case privacy
}

public struct CleanupCategory: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let explanation: String
    public let symbol: String
    public let group: CleanupGroup
    /// Folders this category may delete inside. Every remove goes through a `PathGuard` built from these.
    public let roots: [URL]
    /// Exact paths that may be removed even though their parent isn't a root (e.g. ~/.pub-cache).
    public let exactPaths: [URL]
    /// Whether items may be deleted permanently instead of moved to the Trash (caches yes, documents never).
    public let allowsPermanentDelete: Bool
    /// Items inside the Trash can only be deleted permanently.
    public let alwaysPermanent: Bool
    public var items: [CleanupItem]
    /// Set when the scan could not read the location (usually missing Full Disk Access).
    public var note: String?

    public init(id: String, title: String, explanation: String, symbol: String, group: CleanupGroup, roots: [URL], exactPaths: [URL] = [],
                allowsPermanentDelete: Bool = false, alwaysPermanent: Bool = false, items: [CleanupItem] = [], note: String? = nil) {
        self.id = id
        self.title = title
        self.explanation = explanation
        self.symbol = symbol
        self.group = group
        self.roots = roots
        self.exactPaths = exactPaths
        self.allowsPermanentDelete = allowsPermanentDelete
        self.alwaysPermanent = alwaysPermanent
        self.items = items
        self.note = note
    }

    public var guardrail: PathGuard { PathGuard(allowedRoots: roots, allowedItems: exactPaths) }

    public var totalSize: Int64 { items.reduce(0) { $0 + ($1.size ?? 0) } }
    public var defaultSelectedSize: Int64 { items.filter(\.selectedByDefault).reduce(0) { $0 + ($1.size ?? 0) } }
}

/// Everything a rule needs to know about the machine. Injected so tests can use a fake home folder.
public struct CleanupContext: Sendable {
    public let home: URL
    public let runningBundleIDs: Set<String>
    /// Display names of running apps (lowercased), e.g. "claude" for com.anthropic.claudefordesktop.
    public let runningAppNames: Set<String>
    public let now: Date
    /// Project folders to search for build artifacts (node_modules, build, target…).
    public let projectRoots: [URL]
    /// Artifacts untouched for this many days are pre-selected.
    public let staleDays: Int
    /// Finds command-line tools; injectable for tests.
    public let toolLocator: @Sendable (String) -> String?

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                runningBundleIDs: Set<String> = [],
                runningAppNames: Set<String> = [],
                now: Date = Date(),
                projectRoots: [URL] = [],
                staleDays: Int = 30,
                toolLocator: @escaping @Sendable (String) -> String? = ToolLocator.find) {
        self.home = home
        self.runningBundleIDs = runningBundleIDs
        self.runningAppNames = Set(runningAppNames.map { $0.lowercased() })
        self.now = now
        self.projectRoots = projectRoots
        self.staleDays = staleDays
        self.toolLocator = toolLocator
    }

    public func path(_ relative: String) -> URL { home.appendingPathComponent(relative) }

    /// True if a cache/log folder name belongs to an app that is running right now.
    public func isInUse(_ folderName: String) -> Bool {
        let stem = (folderName as NSString).deletingPathExtension.lowercased()
        return runningAppNames.contains(folderName.lowercased()) || runningAppNames.contains(stem)
            || SystemJunkRules.belongsToRunningApp(folderName, running: runningBundleIDs)
    }
}

public protocol CleanupRule: Sendable {
    var id: String { get }
    func scan(_ context: CleanupContext) async -> CleanupCategory
}

/// Finds developer tools in the usual install locations (apps launched from Finder don't inherit the shell PATH).
public enum ToolLocator {
    public static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin",
                                     "/Applications/Docker.app/Contents/Resources/bin"]

    @Sendable public static func find(_ name: String) -> String? {
        for dir in searchPaths {
            let path = dir + "/" + name
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }
}

/// Shared scanning helpers.
public enum ScanHelpers {
    static let resourceKeys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .isSymbolicLinkKey]

    /// Direct children of `directory` (hidden files included), or nil if the folder can't be read.
    public static func children(of directory: URL) -> [URL]? {
        try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: resourceKeys, options: [])
            .filter { $0.lastPathComponent != ".DS_Store" && $0.lastPathComponent != ".localized" }
    }

    public static func modificationDate(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    public static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    public static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Measures many paths concurrently.
    public static func sizes(of urls: [URL]) async -> [URL: Int64] {
        await withTaskGroup(of: (URL, Int64).self) { group in
            for url in urls {
                group.addTask { (url, DiskUsage.allocatedSize(of: url)) }
            }
            var result: [URL: Int64] = [:]
            for await (url, size) in group { result[url] = size }
            return result
        }
    }

    /// Turns paths into items (measured concurrently), dropping empty ones and sorting biggest first.
    public static func items(for urls: [URL], title: (URL) -> String = { $0.lastPathComponent },
                             detail: (URL) -> String = { _ in "" },
                             selected: (URL, Date?) -> Bool = { _, _ in true },
                             inUse: (URL) -> Bool = { _ in false }) async -> [CleanupItem] {
        let sizes = await sizes(of: urls)
        return urls.compactMap { url -> CleanupItem? in
            let size = sizes[url] ?? 0
            guard size > 0 else { return nil }
            let modified = modificationDate(url)
            return CleanupItem(title: title(url), detail: detail(url), action: .remove(url), size: size,
                               lastModified: modified, selectedByDefault: selected(url, modified), inUse: inUse(url))
        }
        .sorted { ($0.size ?? 0) > ($1.size ?? 0) }
    }

    static func daysAgo(_ date: Date?, now: Date) -> Int? {
        guard let date = date else { return nil }
        return Int(now.timeIntervalSince(date) / 86_400)
    }
}
