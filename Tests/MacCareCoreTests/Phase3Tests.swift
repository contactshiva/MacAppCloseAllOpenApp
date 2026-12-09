import XCTest
@testable import MacCareCore

final class VersionAndUpdatesTests: XCTestCase {
    func testVersionCompare() {
        XCTAssertTrue(VersionCompare.isNewer("1.10", than: "1.9"))
        XCTAssertTrue(VersionCompare.isNewer("2.0", than: "1.99.9"))
        XCTAssertTrue(VersionCompare.isNewer("1.17.0_1", than: "1.17.0"))
        XCTAssertFalse(VersionCompare.isNewer("1.0", than: "1.0.0"))
        XCTAssertFalse(VersionCompare.isNewer("33.0.3", than: "33.1.0"))
        XCTAssertEqual(VersionCompare.compare("2026-12-03", "2026-11-05"), .orderedDescending)
    }

    func testHomebrewJSON() {
        let json = """
        {"formulae":[{"name":"gh","installed_versions":["2.103.3"],"current_version":"2.106.1","pinned":false},
                     {"name":"node","installed_versions":["20.1.0"],"current_version":"22.0.0","pinned":true}],
         "casks":[{"name":"visual-studio-code","installed_versions":["1.100"],"current_version":"1.101"}]}
        """
        let updates = HomebrewUpdates.parse(Data(json.utf8))
        XCTAssertEqual(updates.map(\.name), ["visual-studio-code", "gh", "node"])
        XCTAssertEqual(updates[0].source, .homebrewCask)
        XCTAssertEqual(updates[1].latestVersion, "2.106.1")
        XCTAssertTrue(updates[2].pinned)
        XCTAssertTrue(HomebrewUpdates.parse(Data("not json".utf8)).isEmpty)
    }

    func testAppcastSkipsBetaAndDeltas() {
        let xml = """
        <?xml version="1.0"?>
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0"><channel>
          <item><title>33.1.0</title><sparkle:channel>beta</sparkle:channel>
            <sparkle:version>4723</sparkle:version><sparkle:shortVersionString>33.1.0</sparkle:shortVersionString>
            <enclosure url="https://x/beta.dmg"/></item>
          <item><title>33.0.3</title><sparkle:version>4497</sparkle:version>
            <sparkle:shortVersionString>33.0.3</sparkle:shortVersionString>
            <enclosure url="https://x/a.dmg"/>
            <sparkle:deltas><enclosure url="https://x/d" sparkle:shortVersionString="99.0"/></sparkle:deltas></item>
          <item><title>Old</title><enclosure url="https://x/old.dmg" sparkle:version="100" sparkle:shortVersionString="32.5"/></item>
        </channel></rss>
        """
        XCTAssertEqual(SparkleUpdates.latestVersion(inAppcast: Data(xml.utf8)), "33.0.3")
    }

    func testSparkleCandidatesNeedHTTPSFeed() throws {
        let home = try FakeHome()
        func app(_ name: String, feed: String?) throws -> InstalledApp {
            let url = try home.dir("Apps/\(name).app/Contents")
            var info: [String: Any] = ["CFBundleIdentifier": "com.example.\(name)", "CFBundleShortVersionString": "1.0"]
            if let feed = feed { info["SUFeedURL"] = feed }
            NSDictionary(dictionary: info).write(to: url.appendingPathComponent("Info.plist"), atomically: true)
            return InstalledApps.read(url.deletingLastPathComponent())!
        }
        let apps = [try app("Secure", feed: "https://example.com/appcast.xml"),
                    try app("Insecure", feed: "http://example.com/appcast.xml"),
                    try app("NoFeed", feed: nil)]
        XCTAssertEqual(SparkleUpdates.candidates(apps).map(\.app.name), ["Secure"])
    }

    func testMasParser() {
        let output = "497799835 Xcode (15.0 -> 15.1)\n1295203466 Microsoft Remote Desktop (10.9.1 -> 10.9.2)\n"
        let updates = AppStoreUpdates.parse(output)
        XCTAssertEqual(updates.map(\.name), ["Xcode", "Microsoft Remote Desktop"])
        XCTAssertEqual(updates[1].latestVersion, "10.9.2")
    }
}

final class DuplicateFinderTests: XCTestCase {
    func testFindsTrueDuplicatesOnly() async throws {
        let home = try FakeHome()
        let content = Data((0..<300_000).map { UInt8($0 % 251) })
        var sameSizeDifferentTail = content
        sameSizeDifferentTail[299_999] = 0   // same size, same first 64 KB, different end
        try content.write(to: try home.file("A/photo.jpg", bytes: 1))
        try content.write(to: try home.file("B/photo copy.jpg", bytes: 1))
        try content.write(to: try home.file("B/nested/photo (1).jpg", bytes: 1))
        try sameSizeDifferentTail.write(to: try home.file("A/other.jpg", bytes: 1))
        try home.file("A/small1.txt", bytes: 10)
        try home.file("A/small2.txt", bytes: 10)  // identical but under the minimum size

        // Make A/photo.jpg the oldest so it's kept.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)],
                                              ofItemAtPath: home.url.appendingPathComponent("A/photo.jpg").path)

        let groups = await DuplicateFinder.find(in: [home.url.appendingPathComponent("A"), home.url.appendingPathComponent("B")],
                                                options: .init(minimumSize: 100_000))
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].files.count, 3)
        XCTAssertEqual(groups[0].files.first?.url.lastPathComponent, "photo.jpg")
        XCTAssertEqual(groups[0].wasted, 600_000)
    }

    func testCodeProjectsAreSkipped() async throws {
        let home = try FakeHome()
        let content = Data(repeating: 9, count: 200_000)
        try content.write(to: try home.file("Docs/report.pdf", bytes: 1))
        try content.write(to: try home.file("Docs/report copy.pdf", bytes: 1))
        try home.file("Docs/myapp/pubspec.yaml")
        try content.write(to: try home.file("Docs/myapp/assets/report.pdf", bytes: 1))
        try content.write(to: try home.file("Docs/myapp/build/out/report.pdf", bytes: 1))
        try content.write(to: try home.file("Docs/web/node_modules/pkg/report.pdf", bytes: 1))

        let groups = await DuplicateFinder.find(in: [home.url.appendingPathComponent("Docs")], options: .init(minimumSize: 1000))
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(Set(groups[0].files.map { $0.url.lastPathComponent }), ["report.pdf", "report copy.pdf"])
        XCTAssertTrue(groups[0].files.allSatisfy { !$0.url.path.contains("myapp") && !$0.url.path.contains("node_modules") })

        let all = await DuplicateFinder.find(in: [home.url.appendingPathComponent("Docs")],
                                             options: .init(minimumSize: 1000, skipCodeProjects: false))
        XCTAssertEqual(all.first?.files.count, 5)
    }

    func testShortReadIsNotHashed() throws {
        let home = try FakeHome()
        let file = try home.file("x.bin", bytes: 1000)
        XCTAssertNotNil(DuplicateFinder.hash(file, limit: nil, expectedSize: 1000))
        XCTAssertNil(DuplicateFinder.hash(file, limit: nil, expectedSize: 5000), "fewer bytes than expected → no hash")
        XCTAssertNotNil(DuplicateFinder.hash(file, limit: 100, expectedSize: 1000), "partial hash reads only the limit")
        XCTAssertNil(DuplicateFinder.hash(home.url.appendingPathComponent("missing"), limit: nil))
    }

    func testHardLinksAreNotDuplicates() async throws {
        let home = try FakeHome()
        let original = try home.file("A/big.bin", bytes: 200_000)
        try FileManager.default.linkItem(at: original, to: home.url.appendingPathComponent("A/link.bin"))
        let groups = await DuplicateFinder.find(in: [home.url.appendingPathComponent("A")], options: .init(minimumSize: 1000))
        XCTAssertTrue(groups.isEmpty)
    }
}

final class AutomationTests: XCTestCase {
    func testURLParsing() {
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://quit-all")!), .quitAll(force: false, profile: nil))
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://quit-all?profile=Coding&force=1")!), .quitAll(force: true, profile: "Coding"))
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://undo")!), .undoQuit)
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://smart-scan")!), .smartScan)
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://open/security")!), .open(section: "security"))
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://open?section=cleanup")!), .open(section: "cleanup"))
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://keep-awake?minutes=30")!), .keepAwake(minutes: 30))
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://keep-awake")!), .keepAwake(minutes: nil))
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://keep-awake?off")!), .keepAwakeOff)
        XCTAssertEqual(AutomationCommand.parse(URL(string: "maccare://maintenance/quickLook")!), .maintenance(taskID: "quickLook"))
        XCTAssertNil(AutomationCommand.parse(URL(string: "maccare://rm-rf")!))
        XCTAssertEqual(AutomationCommand.parse(URL(string: "macassistant://undo")!), .undoQuit, "old links keep working")
        XCTAssertNil(AutomationCommand.parse(URL(string: "https://quit-all")!))
        XCTAssertTrue(AutomationCommand.quitAll(force: false, profile: nil).isDestructive)
        XCTAssertFalse(AutomationCommand.smartScan.isDestructive)
    }

    func testLowDiskPolicy() {
        let low = VolumeSpace(total: 1000, available: 50)   // 5% free
        let fine = VolumeSpace(total: 1000, available: 300)
        let now = Date()
        XCTAssertTrue(AlertPolicy.shouldAlertLowDisk(low, thresholdPercent: 10, lastAlert: nil, now: now))
        XCTAssertFalse(AlertPolicy.shouldAlertLowDisk(low, thresholdPercent: 10, lastAlert: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(AlertPolicy.shouldAlertLowDisk(low, thresholdPercent: 10, lastAlert: now.addingTimeInterval(-90_000), now: now))
        XCTAssertFalse(AlertPolicy.shouldAlertLowDisk(fine, thresholdPercent: 10, lastAlert: nil, now: now))
    }

    func testWeeklyScanPolicy() {
        let now = Date()
        XCTAssertTrue(AlertPolicy.shouldRunWeeklyScan(lastScan: nil, now: now))
        XCTAssertFalse(AlertPolicy.shouldRunWeeklyScan(lastScan: now.addingTimeInterval(-86_400), now: now))
        XCTAssertTrue(AlertPolicy.shouldRunWeeklyScan(lastScan: now.addingTimeInterval(-8 * 86_400), now: now))
        XCTAssertFalse(AlertPolicy.scanWorthNotifying(bytes: 10_000_000))
        XCTAssertTrue(AlertPolicy.scanWorthNotifying(bytes: 2_000_000_000))
    }

    func testProfilesPersist() {
        let name = "MacCareTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SettingsManager(defaults: defaults)
        XCTAssertTrue(settings.quitProfiles.isEmpty)
        XCTAssertTrue(settings.weeklyScan)
        XCTAssertTrue(settings.lowDiskAlert)
        XCTAssertFalse(settings.allowURLQuit)
        settings.quitProfiles = [QuitProfile(name: "Coding", keepBundleIDs: ["com.apple.dt.Xcode", "com.apple.Terminal"])]
        let reloaded = SettingsManager(defaults: defaults)
        XCTAssertEqual(reloaded.profile(named: "coding")?.keepBundleIDs, ["com.apple.dt.Xcode", "com.apple.Terminal"])
    }
}
