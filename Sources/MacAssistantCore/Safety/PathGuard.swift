import Foundation

public enum PathGuardError: Error, Equatable, CustomStringConvertible {
    case notAbsolute(String)
    case protectedSystemPath(String)
    case outsideAllowedRoots(String)
    case isAllowedRootItself(String)

    public var description: String {
        switch self {
        case .notAbsolute(let p): return "Refusing relative path: \(p)"
        case .protectedSystemPath(let p): return "Refusing protected system path: \(p)"
        case .outsideAllowedRoots(let p): return "Path is outside the allowed cleanup locations: \(p)"
        case .isAllowedRootItself(let p): return "Refusing to remove a cleanup root itself: \(p)"
        }
    }
}

/// The single gate every delete/trash operation must pass through.
///
/// A path is allowed only when, after resolving `..` and symlinks, it lies strictly *inside* one of the
/// allowed roots and not inside any protected system location.
public struct PathGuard: Sendable {
    public let allowedRoots: [URL]
    /// Exact items that may be removed themselves (e.g. ~/.pub-cache) without allowing their parent folder.
    public let allowedItems: [URL]

    /// Locations that are never touched, even if an allowed root were misconfigured to contain them.
    public static let protectedPrefixes: [String] = [
        "/System", "/usr", "/bin", "/sbin", "/etc", "/var", "/private/etc", "/private/var/db",
        "/private/var/root", "/private/var/vm", "/private/var/protected",
        "/Library/Apple", "/Applications/Utilities", "/cores", "/dev", "/Volumes/Recovery"
    ]

    public init(allowedRoots: [URL], allowedItems: [URL] = []) {
        self.allowedRoots = allowedRoots.map { PathGuard.canonical($0) }
        self.allowedItems = allowedItems.map { PathGuard.canonical($0) }
    }

    /// Default roots for Phase 0: user-level caches, logs, developer data and Trash.
    /// Feature modules extend this list explicitly when they add new categories.
    public static func defaultUserRoots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> PathGuard {
        PathGuard(allowedRoots: [
            home.appendingPathComponent("Library/Caches"),
            home.appendingPathComponent("Library/Logs"),
            home.appendingPathComponent("Library/Developer/Xcode/DerivedData"),
            home.appendingPathComponent("Library/Developer/Xcode/Archives"),
            home.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport"),
            home.appendingPathComponent("Library/Developer/CoreSimulator/Caches"),
            home.appendingPathComponent(".Trash")
        ])
    }

    /// Resolves `..`, `.` and every symlink with `realpath(3)` (so `/var/...` becomes `/private/var/...`).
    /// For paths that don't exist yet, the deepest existing ancestor is resolved and the rest appended.
    /// (Foundation's `resolvingSymlinksInPath` is not used: it rewrites `/private/var` back to `/var`.)
    public static func canonical(_ url: URL) -> URL {
        var existing = url.standardizedFileURL
        var remainder: [String] = []
        while existing.path != "/" {
            if let resolved = realpath(existing.path, nil) {
                defer { free(resolved) }
                var result = URL(fileURLWithPath: String(cString: resolved))
                for component in remainder.reversed() {
                    result.appendPathComponent(component)
                }
                return result
            }
            remainder.append(existing.lastPathComponent)
            existing.deleteLastPathComponent()
        }
        return url.standardizedFileURL
    }

    /// Returns the canonical URL if the path may be removed, otherwise throws.
    @discardableResult
    public func validate(_ url: URL) throws -> URL {
        guard url.isFileURL, url.path.hasPrefix("/") else {
            throw PathGuardError.notAbsolute(url.path)
        }

        // Resolve the parent so a symlink *named* inside a root can be removed without following it
        // to its target, while a symlinked parent directory that escapes the root is still caught.
        let standardized = url.standardizedFileURL
        let parent = PathGuard.canonical(standardized.deletingLastPathComponent())
        let resolved = parent.appendingPathComponent(standardized.lastPathComponent)
        let path = resolved.path

        for prefix in PathGuard.protectedPrefixes where path == prefix || path.hasPrefix(prefix + "/") {
            throw PathGuardError.protectedSystemPath(path)
        }

        if allowedItems.contains(where: { $0.path == path }) {
            return resolved
        }

        for root in allowedRoots {
            let rootPath = root.path
            if path == rootPath {
                throw PathGuardError.isAllowedRootItself(path)
            }
            if path.hasPrefix(rootPath + "/") {
                return resolved
            }
        }
        throw PathGuardError.outsideAllowedRoots(path)
    }

    public func isAllowed(_ url: URL) -> Bool {
        (try? validate(url)) != nil
    }
}
