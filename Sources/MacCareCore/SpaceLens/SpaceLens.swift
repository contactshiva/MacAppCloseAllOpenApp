import Foundation

/// One entry in the Space Lens drill-down list.
public struct SpaceNode: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let size: Int64
    public let isDirectory: Bool
    public let isPackage: Bool
    public let lastModified: Date?

    /// Folders you can open in Space Lens (apps and other bundles are treated as files).
    public var isBrowsable: Bool { isDirectory && !isPackage }
}

public struct SpaceListing: Sendable {
    public let directory: URL
    public let children: [SpaceNode]
    public let unreadableCount: Int
    public var total: Int64 { children.reduce(0) { $0 + $1.size } }
}

public enum SpaceLens {
    /// Lists a folder's children with their full sizes, biggest first. Children are measured concurrently;
    /// `progress` receives the partial listing each time another child finishes.
    public static func list(_ directory: URL, progress: (@Sendable (SpaceListing) async -> Void)? = nil) async -> SpaceListing {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .contentModificationDateKey]
        guard let children = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: []) else {
            return SpaceListing(directory: directory, children: [], unreadableCount: 1)
        }
        let nodes: [SpaceNode] = await withTaskGroup(of: SpaceNode?.self) { group in
            for child in children {
                group.addTask {
                    let values = try? child.resourceValues(forKeys: keys)
                    if values?.isSymbolicLink == true { return nil }
                    let size = DiskUsage.allocatedSize(of: child)
                    return SpaceNode(url: child, name: child.lastPathComponent, size: size,
                                     isDirectory: values?.isDirectory == true, isPackage: values?.isPackage == true,
                                     lastModified: values?.contentModificationDate)
                }
            }
            var result: [SpaceNode] = []
            var lastReport = Date.distantPast
            for await node in group {
                if let node = node { result.append(node) }
                // Throttled so folders with thousands of entries don't re-sort on every file.
                if let progress = progress, Date().timeIntervalSince(lastReport) > 0.25 {
                    lastReport = Date()
                    await progress(SpaceListing(directory: directory, children: result.sorted { $0.size > $1.size }, unreadableCount: 0))
                }
            }
            return result
        }
        return SpaceListing(directory: directory,
                            children: nodes.sorted { $0.size > $1.size },
                            unreadableCount: 0)
    }

    /// Spotlight query for big files (and, optionally, ones not opened for a long time).
    /// Spotlight is used because it answers in milliseconds instead of walking the whole disk.
    public static func largeFiles(in scope: URL, minimumBytes: Int64, notUsedForDays: Int? = nil, limit: Int = 300) async -> [SpaceNode] {
        guard let mdfind = ToolLocator.find("mdfind") else { return [] }
        var query = "kMDItemFSSize > \(minimumBytes)"
        if let days = notUsedForDays {
            query += " && (kMDItemLastUsedDate < $time.today(-\(days)) || (kMDItemLastUsedDate != * && kMDItemFSContentChangeDate < $time.today(-\(days))))"
        }
        guard let output = try? await ProcessRunner.run(mdfind, ["-onlyin", scope.path, query], timeout: 60) else { return [] }
        let paths = output.stdout.split(separator: "\n").map(String.init)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        let nodes: [SpaceNode] = paths.compactMap { path in
            let url = URL(fileURLWithPath: path)
            guard let values = try? url.resourceValues(forKeys: keys), values.isDirectory != true else { return nil }
            let size = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
            guard size >= minimumBytes else { return nil }
            return SpaceNode(url: url, name: url.lastPathComponent, size: size, isDirectory: false,
                             isPackage: false, lastModified: values.contentModificationDate)
        }
        return Array(nodes.sorted { $0.size > $1.size }.prefix(limit))
    }

    /// Guard for removals started from Space Lens: anywhere in the user's home except the Library and iCloud internals.
    public static func removalGuard(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> PathGuard {
        PathGuard(allowedRoots: [home])
    }

    /// Folders Space Lens refuses to remove even though they're inside home.
    public static func isProtectedHomeLocation(_ url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let path = PathGuard.canonical(url).path
        let homePath = PathGuard.canonical(home).path
        let protected = ["Library", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Applications"]
            .map { homePath + "/" + $0 }
        // The standard folders themselves (not their contents), and everything under ~/Library.
        return protected.contains(path) || path.hasPrefix(homePath + "/Library/")
    }
}
