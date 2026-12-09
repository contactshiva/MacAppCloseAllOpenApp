import Foundation

/// The Developer Cleanup module: Xcode, simulators, package-manager caches, Docker and per-project build artifacts.
public enum DeveloperRules {
    /// Rules that only look at fixed locations (fast; used by Smart Scan).
    public static var fixedLocations: [CleanupRule] {
        [XcodeDerivedDataRule(), SimulatorRule(), PackageCachesRule(), DeviceSupportRule(), XcodeArchivesRule(), DockerRule()]
    }

    /// Fixed locations plus the project-folder search.
    public static var all: [CleanupRule] { fixedLocations + [ProjectArtifactsRule()] }
}

public struct XcodeDerivedDataRule: CleanupRule {
    public let id = "derivedData"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Library/Developer/Xcode/DerivedData")
        var category = CleanupCategory(
            id: id, title: "Xcode DerivedData", explanation: "Build products and indexes. Xcode rebuilds them on the next build.",
            symbol: "hammer", group: .developer, roots: [dir], allowsPermanentDelete: true)
        category.items = await ScanHelpers.items(for: ScanHelpers.children(of: dir) ?? [], title: { url in
            // "MyApp-abcdefgh…" → "MyApp"
            let name = url.lastPathComponent
            if let dash = name.lastIndex(of: "-"), name.distance(from: dash, to: name.endIndex) > 20 {
                return String(name[..<dash])
            }
            return name
        })
        return category
    }
}

public struct SimulatorRule: CleanupRule {
    public let id = "simulators"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let caches = context.path("Library/Developer/CoreSimulator/Caches")
        var category = CleanupCategory(
            id: id, title: "iOS Simulators", explanation: "Simulator caches, plus simulators whose iOS version is no longer installed (removed with Xcode's own tool).",
            symbol: "iphone.gen3", group: .developer, roots: [caches], allowsPermanentDelete: true)
        var items = await ScanHelpers.items(for: ScanHelpers.children(of: caches) ?? [], title: { "Simulator cache: " + $0.lastPathComponent })
        if let xcrun = context.toolLocator("xcrun"),
           ScanHelpers.exists(context.path("Library/Developer/CoreSimulator/Devices")) {
            items.append(CleanupItem(
                title: "Delete unavailable simulators",
                detail: "Runs: xcrun simctl delete unavailable",
                action: .command(CleanupCommand(xcrun, ["simctl", "delete", "unavailable"])),
                size: nil))
        }
        category.items = items
        return category
    }
}

public struct DeviceSupportRule: CleanupRule {
    public let id = "deviceSupport"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dirs = ["iOS", "watchOS", "tvOS", "visionOS"].map { context.path("Library/Developer/Xcode/\($0) DeviceSupport") }
        var category = CleanupCategory(
            id: id, title: "Device Support Files", explanation: "Debug symbols Xcode copies from each OS version of devices you've connected. Versions unused for 90+ days are pre-selected; Xcode copies them again if needed.",
            symbol: "cable.connector", group: .developer, roots: dirs, allowsPermanentDelete: true)
        category.items = await ScanHelpers.items(for: dirs.flatMap { ScanHelpers.children(of: $0) ?? [] }, selected: { _, modified in
            (ScanHelpers.daysAgo(modified, now: context.now) ?? 0) >= 90
        })
        return category
    }
}

public struct XcodeArchivesRule: CleanupRule {
    public let id = "archives"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let dir = context.path("Library/Developer/Xcode/Archives")
        var category = CleanupCategory(
            id: id, title: "Xcode Archives", explanation: "App builds you archived for distribution. They're needed to symbolicate crash reports, so nothing is pre-selected.",
            symbol: "archivebox", group: .developer, roots: [dir])
        // Archives are stored as Archives/<date>/<name>.xcarchive
        let archives = (ScanHelpers.children(of: dir) ?? []).flatMap { day in
            (ScanHelpers.children(of: day) ?? []).filter { $0.pathExtension == "xcarchive" }
        }
        category.items = await ScanHelpers.items(for: archives, title: { $0.deletingPathExtension().lastPathComponent },
                                                 detail: { $0.deletingLastPathComponent().lastPathComponent },
                                                 selected: { _, _ in false })
        return category
    }
}

public struct PackageCachesRule: CleanupRule {
    public let id = "packageCaches"

    /// (title, path relative to home, pre-selected, explanation)
    public static let caches: [(String, String, Bool, String)] = [
        ("npm cache", ".npm/_cacache", true, "Downloaded npm packages"),
        ("Yarn cache", "Library/Caches/Yarn", true, "Downloaded Yarn packages"),
        ("pnpm store", "Library/pnpm/store", true, "pnpm's shared package store"),
        ("Bun cache", ".bun/install/cache", true, "Downloaded Bun packages"),
        ("pip cache", "Library/Caches/pip", true, "Downloaded Python wheels"),
        ("Gradle caches", ".gradle/caches", true, "Gradle dependencies and build caches"),
        ("Gradle wrapper distributions", ".gradle/wrapper/dists", false, "Downloaded Gradle versions"),
        ("CocoaPods cache", "Library/Caches/CocoaPods", true, "Downloaded pods"),
        ("Swift Package Manager cache", "Library/Caches/org.swift.swiftpm", true, "Downloaded Swift packages"),
        ("Go build cache", "Library/Caches/go-build", true, "Compiled Go packages"),
        ("Cargo registry cache", ".cargo/registry/cache", true, "Downloaded Rust crates"),
        ("Homebrew downloads", "Library/Caches/Homebrew", true, "Installers Homebrew already used"),
        ("Deno cache", "Library/Caches/deno", true, "Downloaded Deno modules"),
        ("node-gyp headers", "Library/Caches/node-gyp", true, "Node.js headers for native modules"),
        ("Dart / Flutter pub cache", ".pub-cache", false, "Downloaded Dart packages (every Flutter project re-downloads them on next build)"),
        ("Maven repository", ".m2/repository", false, "Downloaded Java dependencies")
    ]

    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        let present = PackageCachesRule.caches.filter { ScanHelpers.exists(context.path($0.1)) }
        let urls = present.map { context.path($0.1) }
        var category = CleanupCategory(
            id: id, title: "Package Manager Caches", explanation: "Packages your tools downloaded. They are downloaded again the next time a project needs them.",
            symbol: "shippingbox.circle", group: .developer,
            roots: [], exactPaths: urls, allowsPermanentDelete: true)
        let sizes = await ScanHelpers.sizes(of: urls)
        category.items = zip(present, urls).compactMap { entry, url in
            guard let size = sizes[url], size > 0 else { return nil }
            return CleanupItem(title: entry.0, detail: "~/" + entry.1 + " · " + entry.3, action: .remove(url),
                               size: size, lastModified: ScanHelpers.modificationDate(url), selectedByDefault: entry.2)
        }
        .sorted { ($0.size ?? 0) > ($1.size ?? 0) }
        return category
    }
}

public struct DockerRule: CleanupRule {
    public let id = "docker"
    public init() {}

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        var category = CleanupCategory(
            id: id, title: "Docker", explanation: "Stopped containers, unused networks, dangling images and build cache. Volumes are kept. Docker must be running.",
            symbol: "cube.box", group: .developer, roots: [])
        if let docker = context.toolLocator("docker") {
            category.items = [CleanupItem(
                title: "Prune unused Docker data",
                detail: "Runs: docker system prune --force",
                action: .command(CleanupCommand(docker, ["system", "prune", "--force"], timeout: 600)),
                size: nil, selectedByDefault: false)]
        }
        return category
    }
}

/// Finds rebuildable build folders inside the project folders the user chose.
public struct ProjectArtifactsRule: CleanupRule {
    public let id = "projectArtifacts"
    public let maxDepth: Int

    /// Folder name → sibling files that prove it's a build artifact (empty = always an artifact).
    public static let artifacts: [String: [String]] = [
        "node_modules": [],
        ".dart_tool": [],
        "DerivedData": [],
        "__pycache__": [],
        ".next": ["package.json"],
        ".nuxt": ["package.json"],
        ".turbo": ["package.json"],
        ".parcel-cache": ["package.json"],
        "build": ["pubspec.yaml", "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"],
        ".gradle": ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts", "gradlew"],
        "target": ["Cargo.toml", "pom.xml"],
        ".build": ["Package.swift"],
        "Pods": ["Podfile"]
    ]

    static let skipDirectories: Set<String> = [".git", ".svn", ".hg", "Library", ".Trash", ".cache", ".venv", "venv"]

    public init(maxDepth: Int = 7) { self.maxDepth = maxDepth }

    public func scan(_ context: CleanupContext) async -> CleanupCategory {
        var category = CleanupCategory(
            id: id, title: "Project Build Folders", explanation: "node_modules, build, .dart_tool, target and similar folders inside your project folders. They're recreated by npm install, flutter pub get, gradle, cargo, etc. Folders untouched for \(context.staleDays)+ days are pre-selected.",
            symbol: "folder.badge.gearshape", group: .developer, roots: context.projectRoots, allowsPermanentDelete: true)
        guard !context.projectRoots.isEmpty else {
            category.note = "Choose your project folders to search them for build folders."
            return category
        }
        var found: [URL] = []
        for root in context.projectRoots {
            found += Self.findArtifacts(in: root, depth: 0, maxDepth: maxDepth)
        }
        let roots = context.projectRoots.map { PathGuard.canonical($0).path }
        category.items = await ScanHelpers.items(for: found, title: { url in
            Self.title(for: url, roots: roots)
        }, detail: { url in
            let path = url.deletingLastPathComponent().path.replacingOccurrences(of: context.home.path, with: "~")
            let days = ScanHelpers.daysAgo(ScanHelpers.modificationDate(url), now: context.now).map { " · changed \($0) days ago" } ?? ""
            return path + days
        }, selected: { _, modified in
            (ScanHelpers.daysAgo(modified, now: context.now) ?? 0) >= context.staleDays
        })
        return category
    }

    /// "calorie/app › build": the project's path below the chosen root, then the artifact name.
    static func title(for artifact: URL, roots: [String]) -> String {
        let parent = PathGuard.canonical(artifact.deletingLastPathComponent()).path
        var project = artifact.deletingLastPathComponent().lastPathComponent
        if let root = roots.filter({ parent.hasPrefix($0 + "/") }).max(by: { $0.count < $1.count }) {
            project = String(parent.dropFirst(root.count + 1))
        }
        return "\(project) › \(artifact.lastPathComponent)"
    }

    static func findArtifacts(in directory: URL, depth: Int, maxDepth: Int) -> [URL] {
        guard depth <= maxDepth, let children = ScanHelpers.children(of: directory) else { return [] }
        let names = Set(children.map(\.lastPathComponent))
        var result: [URL] = []
        for child in children {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
            guard values?.isDirectory == true, values?.isSymbolicLink != true else { continue }
            let name = child.lastPathComponent
            if let markers = artifacts[name], markers.isEmpty || markers.contains(where: names.contains) {
                result.append(child)
                continue // never descend into an artifact
            }
            if skipDirectories.contains(name) || values?.isPackage == true { continue }
            if name.hasPrefix(".") { continue }
            result += findArtifacts(in: child, depth: depth + 1, maxDepth: maxDepth)
        }
        return result
    }
}
