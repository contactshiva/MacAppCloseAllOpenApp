import Foundation
import CryptoKit

public struct DuplicateFile: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let size: Int64
    public let modified: Date?
}

public struct DuplicateGroup: Identifiable, Hashable, Sendable {
    public var id: String { hash }
    public let hash: String
    public let size: Int64
    /// Sorted so the copy to keep (oldest; ties → shortest path) is first.
    public let files: [DuplicateFile]

    /// Space freed by removing every copy but one.
    public var wasted: Int64 { size * Int64(max(files.count - 1, 0)) }
}

/// Finds files with identical content: group by size, then by a hash of the first 64 KB, then by a full SHA-256.
public enum DuplicateFinder {
    public struct Options: Sendable {
        public var minimumSize: Int64 = 1_000_000
        public var includeHidden = false
        /// Skip code projects and build folders: they contain intentional copies (assets, native libraries,
        /// build outputs) and removing one can break a build.
        public var skipCodeProjects = true
        public init(minimumSize: Int64 = 1_000_000, includeHidden: Bool = false, skipCodeProjects: Bool = true) {
            self.minimumSize = minimumSize
            self.includeHidden = includeHidden
            self.skipCodeProjects = skipCodeProjects
        }
    }

    /// Files whose presence marks a folder as a code project.
    public static let projectMarkers = [".git", "package.json", "pubspec.yaml", "build.gradle", "build.gradle.kts",
                                        "settings.gradle", "Package.swift", "Cargo.toml", "pom.xml", "go.mod",
                                        "pyproject.toml", "requirements.txt", "Podfile", "CMakeLists.txt", "Makefile"]

    static func isCodeProject(_ dir: URL) -> Bool {
        let name = dir.lastPathComponent
        if ProjectArtifactsRule.artifacts.keys.contains(name) || name.hasSuffix(".xcodeproj") || name.hasSuffix(".xcworkspace") { return true }
        return projectMarkers.contains { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
    }

    public static func defaultFolders(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        ["Downloads", "Documents", "Desktop", "Pictures", "Movies", "Music"].map { home.appendingPathComponent($0) }
            .filter { ScanHelpers.exists($0) }
    }

    public static func find(in folders: [URL], options: Options = Options(),
                            progress: (@Sendable (String) -> Void)? = nil) async -> [DuplicateGroup] {
        progress?("Listing files…")
        let files = listFiles(folders, options: options)

        // 1. Same size.
        let bySize = Dictionary(grouping: files, by: \.size).values.filter { $0.count > 1 }
        let sizeCandidates = bySize.flatMap { $0 }
        progress?("Comparing \(sizeCandidates.count) files of matching size…")

        // 2. Same first 64 KB.
        let partial = await hashAll(sizeCandidates, limit: 64 * 1024)
        let byPartial = Dictionary(grouping: sizeCandidates.filter { partial[$0.url] != nil }) { "\($0.size)-\(partial[$0.url]!)" }
            .values.filter { $0.count > 1 }

        // 3. Same full content.
        let fullCandidates = byPartial.flatMap { $0 }
        progress?("Verifying \(fullCandidates.count) files…")
        let full = await hashAll(fullCandidates, limit: nil)
        let groups = Dictionary(grouping: fullCandidates.filter { full[$0.url] != nil }) { "\($0.size)-\(full[$0.url]!)" }
            .compactMap { key, members -> DuplicateGroup? in
                guard members.count > 1 else { return nil }
                let sorted = members.sorted {
                    let a = $0.modified ?? .distantFuture, b = $1.modified ?? .distantFuture
                    return a == b ? $0.url.path.count < $1.url.path.count : a < b
                }
                return DuplicateGroup(hash: key, size: members[0].size, files: sorted)
            }
        return groups.sorted { $0.wasted > $1.wasted }
    }

    static func listFiles(_ folders: [URL], options: Options) -> [DuplicateFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey,
                                      .fileResourceIdentifierKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        var seenInodes = Set<String>()
        var result: [DuplicateFile] = []
        let enumOptions: FileManager.DirectoryEnumerationOptions = options.includeHidden ? [.skipsPackageDescendants] : [.skipsHiddenFiles, .skipsPackageDescendants]
        for folder in folders {
            guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: enumOptions, errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in enumerator {
                if options.skipCodeProjects, (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    if isCodeProject(url) { enumerator.skipDescendants() }
                    continue
                }
                guard let values = try? url.resourceValues(forKeys: Set(keys)),
                      values.isRegularFile == true, values.isSymbolicLink != true,
                      let size = values.fileSize, Int64(size) >= options.minimumSize else { continue }
                // iCloud files that aren't downloaded: reading them would download them. Skip.
                if values.isUbiquitousItem == true, values.ubiquitousItemDownloadingStatus != .current { continue }
                // Hard links to the same file are one file, not duplicates.
                if let identifier = values.fileResourceIdentifier.map({ "\($0)" }), !seenInodes.insert(identifier).inserted { continue }
                result.append(DuplicateFile(url: url, size: Int64(size), modified: values.contentModificationDate))
            }
        }
        return result
    }

    static func hashAll(_ files: [DuplicateFile], limit: Int?) async -> [URL: String] {
        await withTaskGroup(of: (URL, String?).self) { group in
            var iterator = files.makeIterator()
            // Bounded concurrency keeps disk I/O sane.
            for _ in 0..<min(8, files.count) {
                if let file = iterator.next() { group.addTask { (file.url, hash(file.url, limit: limit, expectedSize: file.size)) } }
            }
            var result: [URL: String] = [:]
            for await (url, digest) in group {
                if let digest = digest { result[url] = digest }
                if let file = iterator.next() { group.addTask { (file.url, hash(file.url, limit: limit, expectedSize: file.size)) } }
            }
            return result
        }
    }

    /// SHA-256 of the first `limit` bytes (or the whole file). Returns nil on any read error or if fewer bytes
    /// than expected could be read, so unreadable files are never reported as identical.
    static func hash(_ url: URL, limit: Int?, expectedSize: Int64? = nil) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        let target: Int64? = expectedSize.map { size in limit.map { min(Int64($0), size) } ?? size }
        var remaining = limit ?? Int.max
        var total: Int64 = 0
        while remaining > 0 {
            let chunk = min(1 << 20, remaining)
            let data: Data?
            do { data = try handle.read(upToCount: chunk) } catch { return nil }
            guard let bytes = data, !bytes.isEmpty else { break }
            hasher.update(data: bytes)
            remaining -= bytes.count
            total += Int64(bytes.count)
        }
        if let target = target, total != target { return nil }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
