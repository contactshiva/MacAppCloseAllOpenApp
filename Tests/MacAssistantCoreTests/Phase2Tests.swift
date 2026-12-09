import XCTest
@testable import MacAssistantCore

final class MaintenanceTasksTests: XCTestCase {
    func testAllTasksAvailableOnThisMacAndWellFormed() {
        let tasks = MaintenanceTasks.all(uid: 501)
        XCTAssertEqual(Set(tasks.map(\.id)).count, tasks.count, "ids are unique")
        for task in tasks {
            XCTAssertFalse(task.whenToUse.isEmpty, task.id)
            XCTAssertTrue(task.commands.allSatisfy { $0.executable.hasPrefix("/") }, "\(task.id) uses absolute paths")
        }
        // Every tool these tasks use ships with macOS.
        XCTAssertTrue(tasks.allSatisfy(\.isAvailable), tasks.filter { !$0.isAvailable }.map(\.id).joined(separator: ", "))
    }

    func testShellLineQuotesArguments() {
        let task = MaintenanceTask(id: "t", title: "t", symbol: "", category: .disk, whenToUse: "x", effect: "x",
                                   commands: [CleanupCommand("/bin/echo", ["a b", "it's", "plain-1.0"]),
                                              CleanupCommand("/usr/bin/true", [])],
                                   requiresAdmin: true)
        XCTAssertEqual(task.shellLine, #"/bin/echo 'a b' 'it'\''s' plain-1.0; /usr/bin/true"#)
    }

    func testFlushDNSShellLine() {
        let dns = MaintenanceTasks.all().first { $0.id == "flushDNS" }!
        XCTAssertTrue(dns.requiresAdmin)
        XCTAssertEqual(dns.shellLine, "/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder")
    }

    func testRunNonAdminTask() async {
        let task = MaintenanceTask(id: "echo", title: "Echo", symbol: "", category: .interface, whenToUse: "x", effect: "x",
                                   commands: [CleanupCommand("/bin/echo", ["hello"])])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let result = await MaintenanceTasks.run(task, log: OperationLog(fileURL: dir.appendingPathComponent("log")))
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.output, "hello")
    }

    func testKillallNotRunningIsNotAFailure() async {
        let task = MaintenanceTask(id: "k", title: "k", symbol: "", category: .interface, whenToUse: "x", effect: "x",
                                   commands: [CleanupCommand("/usr/bin/killall", ["NoSuchProcessForMacAssistantTests"])])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let result = await MaintenanceTasks.run(task, log: OperationLog(fileURL: dir.appendingPathComponent("log")))
        XCTAssertTrue(result.succeeded)
    }
}

final class SecurityChecksTests: XCTestCase {
    func testParsers() {
        XCTAssertEqual(SecurityChecks.parseFileVault("FileVault is On.\n"), .good)
        XCTAssertEqual(SecurityChecks.parseFileVault("FileVault is Off.\n"), .bad)
        XCTAssertEqual(SecurityChecks.parseFileVault("FileVault is Off, but will be enabled after the next restart."), .bad)
        XCTAssertEqual(SecurityChecks.parseFileVault("Encryption in progress: Percent completed = 40"), .warning)
        XCTAssertEqual(SecurityChecks.parseFirewall("Firewall is enabled. (State = 1)"), .good)
        XCTAssertEqual(SecurityChecks.parseFirewall("Firewall is disabled. (State = 0)"), .warning)
        XCTAssertEqual(SecurityChecks.parseSIP("System Integrity Protection status: enabled."), .good)
        XCTAssertEqual(SecurityChecks.parseSIP("System Integrity Protection status: disabled."), .bad)
        XCTAssertEqual(SecurityChecks.parseGatekeeper("assessments enabled"), .good)
        XCTAssertEqual(SecurityChecks.parseGatekeeper("assessments disabled"), .bad)
        XCTAssertEqual(SecurityChecks.parseGatekeeper(""), .unknown)
    }

    func testPendingUpdatesParser() {
        let output = """
        Software Update Tool

        Finding available software
        Software Update found the following new or updated software:
        * Label: macOS Tahoe 27.2.1-25C100
        \tTitle: macOS Tahoe 27.2.1, Version: 27.2.1, Size: 1234567KiB, Recommended: YES, Action: restart,
        * Label: Safari27.2
        \tTitle: Safari, Version: 27.2, Size: 99000KiB, Recommended: YES,
        """
        XCTAssertEqual(SecurityChecks.parsePendingUpdates(output), ["macOS Tahoe 27.2.1", "Safari"])
        XCTAssertEqual(SecurityChecks.parsePendingUpdates("No new software available."), [])
    }

    func testAutomaticUpdatesFromPlist() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("su-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let plist = dir.appendingPathComponent("su.plist")

        NSDictionary(dictionary: ["AutomaticallyInstallMacOSUpdates": true]).write(to: plist, atomically: true)
        XCTAssertEqual(SecurityChecks.automaticUpdatesCheck(plist: plist).status, .good)
        NSDictionary(dictionary: ["AutomaticallyInstallMacOSUpdates": false]).write(to: plist, atomically: true)
        XCTAssertEqual(SecurityChecks.automaticUpdatesCheck(plist: plist).status, .warning)
        NSDictionary(dictionary: ["CriticalUpdateInstall": false]).write(to: plist, atomically: true)
        XCTAssertEqual(SecurityChecks.automaticUpdatesCheck(plist: plist).status, .bad)
    }

    func testRunAllOnThisMac() async {
        let checks = await SecurityChecks.runAll()
        XCTAssertEqual(checks.map(\.id), ["fileVault", "firewall", "sip", "gatekeeper", "autoUpdates", "xprotect"])
        // SIP and Gatekeeper are readable without admin on every Mac.
        XCTAssertNotEqual(checks.first { $0.id == "sip" }?.status, .unknown)
        XCTAssertNotEqual(checks.first { $0.id == "gatekeeper" }?.status, .unknown)
    }
}

final class BatteryTests: XCTestCase {
    func testNoBatteryOnDesktop() {
        XCTAssertNil(BatteryInfo.parse(["BatteryInstalled": false, "CycleCount": 0]))
    }

    func testAppleSiliconLaptop() {
        let info = BatteryInfo.parse([
            "BatteryInstalled": true, "CycleCount": 312, "DesignCapacity": 4382,
            "AppleRawMaxCapacity": 3900, "AppleRawCurrentCapacity": 1950,
            "MaxCapacity": 100, "CurrentCapacity": 50, "IsCharging": true, "ExternalConnected": true,
            "Temperature": 3050
        ])!
        XCTAssertEqual(info.chargePercent, 50)
        XCTAssertEqual(info.healthPercent, 89)
        XCTAssertEqual(info.cycleCount, 312)
        XCTAssertEqual(info.condition, "Normal")
        XCTAssertEqual(info.temperatureC ?? 0, 30.5, accuracy: 0.01)
        XCTAssertTrue(info.isCharging)
    }

    func testIntelStyleCapacities() {
        let info = BatteryInfo.parse(["DesignCapacity": 6000, "MaxCapacity": 4200, "CurrentCapacity": 2100, "CycleCount": 900])!
        XCTAssertEqual(info.chargePercent, 50)
        XCTAssertEqual(info.healthPercent, 70)
        XCTAssertEqual(info.condition, "Service Recommended")
    }

    func testCurrentDoesNotCrash() {
        _ = BatteryInfo.current() // nil on desktops, a value on laptops
    }

    func testKeepAwakeStartStop() {
        let awake = KeepAwake()
        awake.start(duration: 60)
        XCTAssertTrue(awake.isActive)
        XCTAssertNotNil(awake.until)
        awake.stop()
        XCTAssertFalse(awake.isActive)
        XCTAssertNil(awake.until)
    }
}

final class LiveStatsTests: XCTestCase {
    func testSamplesCPUAndNetwork() throws {
        let stats = LiveStats()
        _ = stats.sample()
        var x = 0.0
        for i in 0..<3_000_000 { x += sqrt(Double(i)) }
        XCTAssertGreaterThan(x, 0)
        let snap = stats.sample()
        XCTAssertGreaterThan(snap.cpuCores, 0)
        XCTAssertGreaterThan(snap.cpuPercent, 0)
        XCTAssertLessThanOrEqual(snap.cpuPercent, 100)
        XCTAssertNotEqual(snap.pressure, .unknown)
        XCTAssertNotNil(snap.memory)
        let totals = LiveStats.networkTotals()
        XCTAssertGreaterThan(totals.rx + totals.tx, 0, "some traffic since boot")
    }

    func testPressureMapping() {
        XCTAssertEqual(LiveStats.MemoryPressure.fromSysctl(1), .normal)
        XCTAssertEqual(LiveStats.MemoryPressure.fromSysctl(2), .warning)
        XCTAssertEqual(LiveStats.MemoryPressure.fromSysctl(4), .critical)
    }

    func testTopProcessesIncludesSelf() {
        let stats = ProcessStats()
        let rows = stats.topProcesses()
        XCTAssertTrue(rows.contains { $0.pid == getpid() })
        XCTAssertTrue(rows.allSatisfy { !$0.name.isEmpty })
    }
}

final class PrivacyRulesTests: XCTestCase {
    func testChromiumProfilesAndSideFiles() async throws {
        let home = try FakeHome()
        try home.file("Library/Application Support/Google/Chrome/Default/History")
        try home.file("Library/Application Support/Google/Chrome/Default/History-journal")
        try home.file("Library/Application Support/Google/Chrome/Profile 1/Cookies")
        try home.file("Library/Application Support/Google/Chrome/Default/Bookmarks")   // never offered
        try home.file("Library/Application Support/Google/Chrome/Default/Login Data")  // never offered

        let rule = ChromiumHistoryRule(browser: ChromiumBrowser.known[0])
        let category = await rule.scan(home.context())
        XCTAssertEqual(Set(category.items.map(\.title)), ["History", "History (journal)", "Cookies"])
        XCTAssertTrue(category.items.allSatisfy { !$0.selectedByDefault })
        XCTAssertNil(category.note)
    }

    func testRunningBrowserIsNotOffered() async throws {
        let home = try FakeHome()
        try home.file("Library/Application Support/Google/Chrome/Default/History")
        let category = await ChromiumHistoryRule(browser: ChromiumBrowser.known[0]).scan(home.context(running: ["com.google.Chrome"]))
        XCTAssertTrue(category.items.isEmpty)
        XCTAssertNotNil(category.note)
    }

    func testFirefoxKeepsPlaces() async throws {
        let home = try FakeHome()
        try home.file("Library/Application Support/Firefox/Profiles/abc.default/cookies.sqlite")
        try home.file("Library/Application Support/Firefox/Profiles/abc.default/places.sqlite")
        let titles = await FirefoxHistoryRule().scan(home.context()).items.map(\.title)
        XCTAssertEqual(titles, ["Cookies"])
    }

    func testRecentItemsAndDownloadHistory() async throws {
        let home = try FakeHome()
        try home.file("Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentDocuments.sfl3")
        try home.file("Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.FavoriteItems.sfl3") // kept
        try home.file("Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments/com.apple.textedit.sfl3")
        try home.file("Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2")

        let recents = await RecentItemsRule().scan(home.context()).items.map(\.title)
        XCTAssertEqual(Set(recents), ["Recent Documents", "Open Recent: textedit"])

        let downloads = await DownloadHistoryRule().scan(home.context())
        XCTAssertEqual(downloads.items.count, 1)
        XCTAssertTrue(downloads.guardrail.isAllowed(downloads.items[0].url!))
        XCTAssertFalse(downloads.guardrail.isAllowed(home.url.appendingPathComponent("Library/Preferences/com.apple.finder.plist")))
    }

    func testPermissionParser() {
        let output = """
        kTCCServiceCamera|us.zoom.xos|2
        kTCCServiceMicrophone|us.zoom.xos|0
        kTCCServiceScreenCapture|com.obsproject.obs-studio|2
        kTCCServiceUbiquity|com.apple.Notes|2
        garbage
        """
        let parsed = AppPermissions.parse(output)
        XCTAssertEqual(parsed.count, 3)
        XCTAssertEqual(parsed.filter(\.allowed).map(\.serviceName), ["Camera", "Screen Recording"])
    }
}
