import XCTest
@testable import MacCareCore

/// Builds a throwaway home folder so rules run against known files only.
final class FakeHome {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("FakeHome-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func file(_ relative: String, bytes: Int = 8192, modified: Date? = nil) throws -> URL {
        let target = url.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: target)
        if let modified = modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: target.path)
        }
        return target
    }

    @discardableResult
    func dir(_ relative: String, modified: Date? = nil) throws -> URL {
        let target = url.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        if let modified = modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: target.path)
        }
        return target
    }

    func context(running: Set<String> = [], projects: [String] = [], staleDays: Int = 30,
                 tools: [String: String] = [:]) -> CleanupContext {
        CleanupContext(home: url, runningBundleIDs: running, now: Date(),
                       projectRoots: projects.map { url.appendingPathComponent($0) }, staleDays: staleDays,
                       toolLocator: { tools[$0] })
    }
}

private let daysAgo: (Int) -> Date = { Date().addingTimeInterval(-Double($0) * 86_400) }

final class SystemJunkRulesTests: XCTestCase {
    func testUserCachesSkipsDeveloperAndProtectedAndDeselectsRunningApps() async throws {
        let home = try FakeHome()
        try home.file("Library/Caches/com.example.Editor/blob")
        try home.file("Library/Caches/Google/Chrome/cache")
        try home.file("Library/Caches/Homebrew/downloads/x.tar.gz")       // developer module
        try home.file("Library/Caches/com.noteskart.MacCare/x")         // our own
        try home.dir("Library/Caches/empty")                              // empty → dropped

        let category = await UserCachesRule().scan(home.context(running: ["com.google.Chrome"]))
        let byTitle = Dictionary(uniqueKeysWithValues: category.items.map { ($0.title, $0) })

        XCTAssertEqual(Set(byTitle.keys), ["com.example.Editor", "Google"])
        XCTAssertTrue(byTitle["com.example.Editor"]!.selectedByDefault)
        XCTAssertFalse(byTitle["Google"]!.selectedByDefault, "Chrome is running, so its cache must not be pre-selected")
        XCTAssertEqual(byTitle["Google"]!.detail, "App is running — quit it to clean this")
        XCTAssertTrue(byTitle["Google"]!.inUse)
        XCTAssertTrue(category.allowsPermanentDelete)
    }

    func testRunningAppMatching() {
        let running: Set<String> = ["com.google.Chrome", "com.tinyspeck.slackmacgap"]
        XCTAssertTrue(SystemJunkRules.belongsToRunningApp("com.google.Chrome", running: running))
        XCTAssertTrue(SystemJunkRules.belongsToRunningApp("com.google.Chrome.helper", running: running))
        XCTAssertTrue(SystemJunkRules.belongsToRunningApp("google", running: running))
        XCTAssertFalse(SystemJunkRules.belongsToRunningApp("com.apple.Safari", running: running))
        XCTAssertFalse(SystemJunkRules.belongsToRunningApp("com", running: running))
    }

    func testCrashReportsKeepRecentOnesUnselected() async throws {
        let home = try FakeHome()
        try home.file("Library/Logs/DiagnosticReports/Old.ips", modified: daysAgo(30))
        try home.file("Library/Logs/DiagnosticReports/New.ips", modified: daysAgo(1))
        let items = await CrashReportsRule().scan(home.context()).items
        XCTAssertEqual(items.first { $0.title == "Old.ips" }?.selectedByDefault, true)
        XCTAssertEqual(items.first { $0.title == "New.ips" }?.selectedByDefault, false)
    }

    func testLogsOfRunningAppsMatchedByName() async throws {
        let home = try FakeHome()
        try home.file("Library/Logs/Claude/main.log")
        try home.file("Library/Logs/Old Tool/x.log")
        let context = CleanupContext(home: home.url, runningBundleIDs: ["com.anthropic.claudefordesktop"], runningAppNames: ["Claude"])
        let items = await LogsRule().scan(context).items
        XCTAssertEqual(items.first { $0.title == "Claude" }?.selectedByDefault, false)
        XCTAssertEqual(items.first { $0.title == "Old Tool" }?.selectedByDefault, true)
    }

    func testLogsExcludeOwnLogAndCrashReports() async throws {
        let home = try FakeHome()
        try home.file("Library/Logs/SomeApp/app.log")
        try home.file("Library/Logs/MacCare/operations.log")
        try home.file("Library/Logs/DiagnosticReports/x.ips")
        let titles = await LogsRule().scan(home.context()).items.map(\.title)
        XCTAssertEqual(titles, ["SomeApp"])
    }

    func testInstallersAndOldDownloads() async throws {
        let home = try FakeHome()
        try home.file("Downloads/Old.dmg", modified: daysAgo(60))
        try home.file("Downloads/Fresh.pkg", modified: daysAgo(2))
        try home.file("Downloads/thesis.pdf", modified: daysAgo(200))
        try home.file("Downloads/today.pdf")

        let installers = await InstallersRule().scan(home.context()).items
        XCTAssertEqual(Set(installers.map(\.title)), ["Old.dmg", "Fresh.pkg"])
        XCTAssertEqual(installers.first { $0.title == "Old.dmg" }?.selectedByDefault, true)
        XCTAssertEqual(installers.first { $0.title == "Fresh.pkg" }?.selectedByDefault, false)

        let old = await OldDownloadsRule(minimumDays: 90).scan(home.context()).items
        XCTAssertEqual(old.map(\.title), ["thesis.pdf"])
        XCTAssertFalse(old[0].selectedByDefault, "personal files are never pre-selected")
    }

    func testTrashIsAlwaysPermanentAndUnselected() async throws {
        let home = try FakeHome()
        try home.file(".Trash/old.zip")
        let category = await TrashRule().scan(home.context())
        XCTAssertTrue(category.alwaysPermanent)
        XCTAssertEqual(category.items.map(\.selectedByDefault), [false])
    }

    func testIOSBackupUsesDeviceName() async throws {
        let home = try FakeHome()
        let backup = try home.dir("Library/Application Support/MobileSync/Backup/00008030-ABC")
        try home.file("Library/Application Support/MobileSync/Backup/00008030-ABC/Manifest.db")
        NSDictionary(dictionary: ["Device Name": "Arvind's iPhone"]).write(to: backup.appendingPathComponent("Info.plist"), atomically: true)
        let items = await IOSBackupsRule().scan(home.context()).items
        XCTAssertEqual(items.map(\.title), ["Arvind's iPhone"])
        XCTAssertFalse(items[0].selectedByDefault)
    }

    func testMissingLocationsProduceEmptyCategories() async throws {
        let home = try FakeHome()
        let categories = await CleanupEngine.scan(SystemJunkRules.all, context: home.context())
        XCTAssertEqual(categories.count, SystemJunkRules.all.count)
        XCTAssertTrue(categories.allSatisfy { $0.items.isEmpty && $0.note == nil })
    }
}

final class DeveloperRulesTests: XCTestCase {
    func testDerivedDataTitlesStripHash() async throws {
        let home = try FakeHome()
        try home.file("Library/Developer/Xcode/DerivedData/MyApp-abcdefghijklmnopqrstuvwxyz/Build/x")
        try home.file("Library/Developer/Xcode/DerivedData/ModuleCache.noindex/y")
        let titles = await XcodeDerivedDataRule().scan(home.context()).items.map(\.title)
        XCTAssertEqual(Set(titles), ["MyApp", "ModuleCache.noindex"])
    }

    func testSimulatorCommandOnlyWhenXcrunAndDevicesExist() async throws {
        let home = try FakeHome()
        try home.file("Library/Developer/CoreSimulator/Caches/dyld/x")
        var items = await SimulatorRule().scan(home.context()).items
        XCTAssertEqual(items.count, 1)

        try home.dir("Library/Developer/CoreSimulator/Devices")
        items = await SimulatorRule().scan(home.context(tools: ["xcrun": "/usr/bin/xcrun"])).items
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.last?.action, .command(CleanupCommand("/usr/bin/xcrun", ["simctl", "delete", "unavailable"])))
        XCTAssertNil(items.last?.size)
    }

    func testPackageCachesUseParentRootsAndDefaults() async throws {
        let home = try FakeHome()
        try home.file(".npm/_cacache/content/a")
        try home.file(".gradle/caches/modules/b")
        try home.file(".pub-cache/hosted/c")
        let category = await PackageCachesRule().scan(home.context())
        let byTitle = Dictionary(uniqueKeysWithValues: category.items.map { ($0.title, $0) })
        XCTAssertEqual(Set(byTitle.keys), ["npm cache", "Gradle caches", "Dart / Flutter pub cache"])
        XCTAssertEqual(byTitle["Dart / Flutter pub cache"]?.selectedByDefault, false)
        // Exactly the cache folders are removable — not their parents, not their siblings, not home.
        let guardrail = category.guardrail
        XCTAssertTrue(guardrail.isAllowed(home.url.appendingPathComponent(".npm/_cacache")))
        XCTAssertTrue(guardrail.isAllowed(home.url.appendingPathComponent(".pub-cache")))
        XCTAssertFalse(guardrail.isAllowed(home.url.appendingPathComponent(".npm")))
        XCTAssertFalse(guardrail.isAllowed(home.url.appendingPathComponent(".npmrc")))
        XCTAssertFalse(guardrail.isAllowed(home.url.appendingPathComponent("Documents/thesis.pdf")))
    }

    func testDockerOnlyWhenInstalled() async throws {
        let home = try FakeHome()
        let none = await DockerRule().scan(home.context()).items
        XCTAssertTrue(none.isEmpty)
        let some = await DockerRule().scan(home.context(tools: ["docker": "/usr/local/bin/docker"])).items
        XCTAssertEqual(some.count, 1)
        XCTAssertFalse(some[0].selectedByDefault)
    }

    func testProjectArtifactsNeedMarkersAndDontDescend() async throws {
        let home = try FakeHome()
        // Node project: node_modules (stale) with a nested node_modules that must not be listed separately.
        try home.file("code/web/package.json")
        let nm = try home.dir("code/web/node_modules", modified: daysAgo(60))
        try home.file("code/web/node_modules/lib/node_modules/inner/index.js")
        try FileManager.default.setAttributes([.modificationDate: daysAgo(60)], ofItemAtPath: nm.path)
        // Flutter project: build + .dart_tool are artifacts.
        try home.file("code/app/pubspec.yaml")
        try home.file("code/app/build/out.bin")
        try home.file("code/app/.dart_tool/x")
        // A "build" folder without a marker is someone's real folder → ignored.
        try home.file("code/notes/build/plan.md")
        // Rust target with Cargo.toml.
        try home.file("code/rs/Cargo.toml")
        try home.file("code/rs/target/debug/bin", modified: Date())
        // Ignore inside .git
        try home.file("code/web/.git/node_modules/x")

        let category = await ProjectArtifactsRule().scan(home.context(projects: ["code"], staleDays: 30))
        let titles = Set(category.items.map(\.title))
        XCTAssertEqual(titles, ["web › node_modules", "app › build", "app › .dart_tool", "rs › target"])
        XCTAssertEqual(category.items.first { $0.title == "web › node_modules" }?.selectedByDefault, true)
        XCTAssertEqual(category.items.first { $0.title == "rs › target" }?.selectedByDefault, false)
        XCTAssertEqual(category.roots, [home.url.appendingPathComponent("code")])
    }

    func testProjectArtifactsWithoutRootsExplainsWhy() async throws {
        let home = try FakeHome()
        let category = await ProjectArtifactsRule().scan(home.context())
        XCTAssertTrue(category.items.isEmpty)
        XCTAssertNotNil(category.note)
    }
}

final class CleanupEngineTests: XCTestCase {
    func testCleanTrashesSelectedAndRespectsRoots() async throws {
        let home = try FakeHome()
        let cache = try home.file("Library/Caches/com.example/data", bytes: 32_768)
        let outside = try home.file("Documents/keep.txt")
        let log = OperationLog(fileURL: home.url.appendingPathComponent("ops.log"))

        let category = await UserCachesRule().scan(home.context())
        // Smuggle an item outside the category roots into the selection: it must be refused.
        let rogue = CleanupItem(title: "rogue", action: .remove(outside), size: 1)
        let result = await CleanupEngine.clean([(category, category.items + [rogue])], preferPermanent: true, log: log)

        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.deletingLastPathComponent().path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
        XCTAssertEqual(result.itemsRemoved, 1)
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertGreaterThanOrEqual(result.bytesFreed, 32_768)
        XCTAssertTrue(log.recentEntries().contains { $0.action == "delete" })
    }

    func testInUseItemsAreNeverRemovedEvenIfTicked() async throws {
        let home = try FakeHome()
        let chrome = try home.file("Library/Caches/Google/Chrome/data")
        let log = OperationLog(fileURL: home.url.appendingPathComponent("ops.log"))
        let category = await UserCachesRule().scan(home.context(running: ["com.google.Chrome"]))
        let item = try XCTUnwrap(category.items.first { $0.title == "Google" })
        XCTAssertTrue(item.inUse)
        XCTAssertFalse(item.selectedByDefault)
        let result = await CleanupEngine.clean([(category, [item])], preferPermanent: true, log: log)
        XCTAssertEqual(result.itemsRemoved, 0)
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: chrome.path))
    }

    func testPermanentOnlyWhenCategoryAllows() async throws {
        let home = try FakeHome()
        let installer = try home.file("Downloads/Old.dmg", modified: daysAgo(60))
        let log = OperationLog(fileURL: home.url.appendingPathComponent("ops.log"))
        let category = await InstallersRule().scan(home.context())
        XCTAssertFalse(category.allowsPermanentDelete)
        let result = await CleanupEngine.clean([(category, category.items)], preferPermanent: true, dryRun: true, log: log)
        XCTAssertEqual(result.itemsRemoved, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: installer.path), "dry run")
        XCTAssertEqual(log.recentEntries().first?.action, "dry-run-trash", "Downloads are moved to Trash, never deleted outright")
    }

    func testCommandsRun() async throws {
        let home = try FakeHome()
        let category = CleanupCategory(id: "t", title: "t", explanation: "", symbol: "", group: .developer, roots: [],
                                       items: [CleanupItem(title: "echo", action: .command(CleanupCommand("/bin/echo", ["ok"])), size: nil)])
        let result = await CleanupEngine.clean([(category, category.items)], preferPermanent: false,
                                               log: OperationLog(fileURL: home.url.appendingPathComponent("ops.log")))
        XCTAssertEqual(result.commandsRun.count, 1)
        XCTAssertTrue(result.commandsRun[0].succeeded)
        XCTAssertEqual(result.commandsRun[0].output, "ok")
    }
}
