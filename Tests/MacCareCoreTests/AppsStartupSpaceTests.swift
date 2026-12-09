import XCTest
@testable import MacCareCore

final class InstalledAppsTests: XCTestCase {
    private func makeApp(_ home: FakeHome, _ path: String, id: String, name: String, appStore: Bool = false) throws {
        let app = try home.dir(path)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        NSDictionary(dictionary: ["CFBundleIdentifier": id, "CFBundleName": name, "CFBundleShortVersionString": "1.2"])
            .write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
        if appStore { try home.file(path + "/Contents/_MASReceipt/receipt") }
    }

    func testScanFindsAppsOneLevelDeep() throws {
        let home = try FakeHome()
        try makeApp(home, "Apps/Editor.app", id: "com.example.editor", name: "Editor", appStore: true)
        try makeApp(home, "Apps/Suite/Writer.app", id: "com.example.writer", name: "Writer")
        try makeApp(home, "Apps/Suite/Deep/Hidden.app", id: "com.example.hidden", name: "Hidden")
        let apps = InstalledApps.scan(folders: [home.url.appendingPathComponent("Apps")])
        XCTAssertEqual(apps.map(\.name), ["Editor", "Writer"])
        XCTAssertEqual(apps[0].source, .appStore)
        XCTAssertEqual(apps[1].version, "1.2")
    }

    func testLeftoversMatchBundleIDAndNameCarefully() async throws {
        let home = try FakeHome()
        try home.file("Library/Application Support/com.example.editor/db")
        try home.file("Library/Application Support/Editor Pro/settings")      // not an exact name match
        try home.file("Library/Application Support/EditorX/settings")         // different app
        try home.file("Library/Caches/com.example.editor.ShipIt/update")
        try home.file("Library/Preferences/com.example.editor.plist")
        try home.file("Library/Group Containers/ABCDE12345.com.example.editor/shared")
        try home.file("Library/Saved Application State/com.example.editor.savedState/window")
        try home.file("Library/Application Support/Writer/data")             // name match for app "Writer"
        try home.file("Library/Preferences/com.example.editorial.plist")      // different app sharing a prefix

        let editor = await LeftoverFinder.find(bundleID: "com.example.editor", appName: "Editor", home: home.url)
        XCTAssertEqual(Set(editor.map { $0.url.lastPathComponent }), [
            "com.example.editor", "com.example.editor.ShipIt", "com.example.editor.plist",
            "ABCDE12345.com.example.editor", "com.example.editor.savedState"
        ])
        XCTAssertTrue(editor.allSatisfy(\.confident))

        let writer = await LeftoverFinder.find(bundleID: "com.example.writer", appName: "Writer", home: home.url)
        XCTAssertEqual(writer.map { $0.url.lastPathComponent }, ["Writer"])
        XCTAssertFalse(writer[0].confident, "name-only matches must not be pre-selected")

        let notes = await LeftoverFinder.find(bundleID: "com.example.notes", appName: "Notes", home: home.url)
        XCTAssertTrue(notes.isEmpty)
    }

    func testSiblingAppsAreNotMatched() async throws {
        let home = try FakeHome()
        try home.file("Library/Caches/com.google.Chrome/a")
        try home.file("Library/Caches/com.google.Chrome.canary/b")
        try home.file("Library/Preferences/com.google.Chrome.canary.plist")
        try home.file("Library/Saved Application State/com.google.Chrome.canary.savedState/w")
        try home.file("Library/Caches/com.google.Chrome.helper/c")   // helper of Chrome itself → matched
        let found = await LeftoverFinder.find(bundleID: "com.google.Chrome", appName: "Google Chrome", home: home.url,
                                              otherInstalledIDs: ["com.google.Chrome.canary", "com.google.Chrome"])
        XCTAssertEqual(Set(found.map { $0.url.lastPathComponent }), ["com.google.Chrome", "com.google.Chrome.helper"])
    }

    func testLaunchAgentLeftoverByPlistContent() async throws {
        let home = try FakeHome()
        let plist = home.url.appendingPathComponent("Library/LaunchAgents/com.vendor.updater.plist")
        try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        NSDictionary(dictionary: ["Label": "com.example.editor.updater"]).write(to: plist, atomically: true)
        let found = await LeftoverFinder.find(bundleID: "com.example.editor", appName: "Editor", home: home.url)
        XCTAssertEqual(found.map(\.kind), ["Launch Agent"])
    }

    func testOrphans() async throws {
        let home = try FakeHome()
        try home.file("Library/Application Support/com.gone.app/data")
        try home.file("Library/Preferences/com.gone.app.plist")
        try home.file("Library/Preferences/com.here.app.helper.plist")      // helper of an installed app
        try home.file("Library/Preferences/com.apple.finder.plist")         // Apple → never
        try home.file("Library/Caches/Firefox/x")                           // not a bundle ID → never
        try home.file("Library/Caches/com.registered.elsewhere/x")          // LaunchServices knows it
        let orphans = await LeftoverFinder.orphans(home: home.url, installedBundleIDs: ["com.here.app"],
                                                   isInstalled: { $0 == "com.registered.elsewhere" })
        XCTAssertEqual(Set(orphans.map { $0.url.lastPathComponent }), ["com.gone.app", "com.gone.app.plist"])
    }

    func testBundleIDHeuristic() {
        XCTAssertTrue(LeftoverFinder.looksLikeBundleID("com.vendor.App"))
        XCTAssertFalse(LeftoverFinder.looksLikeBundleID("com.vendor"))
        XCTAssertFalse(LeftoverFinder.looksLikeBundleID("Google"))
        XCTAssertFalse(LeftoverFinder.looksLikeBundleID("1.2.3"))
        XCTAssertFalse(LeftoverFinder.looksLikeBundleID("com.vendor.My App"))
    }
}

final class LaunchItemsTests: XCTestCase {
    func testParseAndOrphanDetection() throws {
        let home = try FakeHome()
        let dir = try home.dir("Library/LaunchAgents")
        NSDictionary(dictionary: ["Label": "com.example.live", "ProgramArguments": ["/bin/ls", "-l"], "RunAtLoad": true])
            .write(to: dir.appendingPathComponent("com.example.live.plist"), atomically: true)
        NSDictionary(dictionary: ["Label": "com.example.gone", "Program": "/Applications/Gone.app/Contents/MacOS/agent", "KeepAlive": ["SuccessfulExit": false]])
            .write(to: dir.appendingPathComponent("com.example.gone.plist"), atomically: true)
        try home.file("Library/LaunchAgents/readme.txt")

        let items = LaunchItems.scan(folders: [(dir, .userAgent)])
        XCTAssertEqual(items.map(\.label), ["com.example.gone", "com.example.live"])
        XCTAssertTrue(items[0].isOrphaned)
        XCTAssertTrue(items[0].keepAlive)
        XCTAssertFalse(items[1].isOrphaned)
        XCTAssertTrue(items[1].runAtLoad)
        XCTAssertEqual(items[1].vendorHint, "Example")
    }

    func testParseDisabled() {
        let text = """
        disabled services = {
            "com.example.one" => disabled
            "com.example.two" => enabled
            "com.example.three" => true
        }
        """
        XCTAssertEqual(LaunchItems.parseDisabled(text), ["com.example.one", "com.example.three"])
    }
}

final class SpaceLensTests: XCTestCase {
    func testListSortsBySizeAndMarksPackages() async throws {
        let home = try FakeHome()
        try home.file("root/small.txt", bytes: 1_000)
        try home.file("root/big/a.bin", bytes: 200_000)
        try home.file("root/Thing.app/Contents/x", bytes: 50_000)
        let listing = await SpaceLens.list(home.url.appendingPathComponent("root"))
        XCTAssertEqual(listing.children.map(\.name), ["big", "Thing.app", "small.txt"])
        XCTAssertTrue(listing.children[0].isBrowsable)
        XCTAssertFalse(listing.children[1].isBrowsable)
        XCTAssertGreaterThanOrEqual(listing.total, 251_000)
    }

    func testProtectedHomeLocations() throws {
        let home = try FakeHome()
        try home.dir("Documents/Project")
        XCTAssertTrue(SpaceLens.isProtectedHomeLocation(home.url.appendingPathComponent("Documents"), home: home.url))
        XCTAssertTrue(SpaceLens.isProtectedHomeLocation(home.url.appendingPathComponent("Library/Preferences"), home: home.url))
        XCTAssertFalse(SpaceLens.isProtectedHomeLocation(home.url.appendingPathComponent("Documents/Project"), home: home.url))
    }
}

final class ProcessStatsTests: XCTestCase {
    func testAttributesOwnProcessToItsExecutableFolder() {
        let stats = ProcessStats()
        let exe = URL(fileURLWithPath: ProcessStats.executablePath(of: getpid())!)
        let folder = exe.deletingLastPathComponent().path
        _ = stats.sample(bundlePaths: [folder])
        // Burn a little CPU so the second sample has something to measure.
        var x = 0.0
        for i in 0..<2_000_000 { x += sqrt(Double(i)) }
        XCTAssertGreaterThan(x, 0)
        let usage = stats.sample(bundlePaths: [folder])[folder]
        XCTAssertNotNil(usage)
        XCTAssertGreaterThan(usage?.memory ?? 0, 1_000_000)
        XCTAssertGreaterThanOrEqual(usage?.processCount ?? 0, 1)
        XCTAssertGreaterThan(usage?.cpu ?? 0, 0)
    }
}
