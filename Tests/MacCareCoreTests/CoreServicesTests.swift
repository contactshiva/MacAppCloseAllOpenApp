import XCTest
@testable import MacCareCore

final class SettingsMigrationTests: XCTestCase {
    private func freshDefaults() -> (UserDefaults, String) {
        let name = "MacCareTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, name)
    }

    func testMigratesLegacyKeysOnce() {
        let (legacy, legacyName) = freshDefaults()
        let (dest, destName) = freshDefaults()
        defer {
            legacy.removePersistentDomain(forName: legacyName)
            dest.removePersistentDomain(forName: destName)
        }

        legacy.set(["com.apple.finder", "com.apple.Music"], forKey: "CloseAll_WhitelistedBundleIDs")
        legacy.set(false, forKey: "CloseAll_PlaySound")
        legacy.set(true, forKey: "CloseAll_DockActionInstantQuit")

        let migrated = SettingsMigration.migrateIfNeeded(from: legacy, to: dest)
        XCTAssertEqual(Set(migrated), [SettingsManager.Keys.whitelistedBundleIDs, SettingsManager.Keys.playSound])

        let settings = SettingsManager(defaults: dest)
        XCTAssertEqual(settings.whitelistedBundleIDs, ["com.apple.finder", "com.apple.Music"])
        XCTAssertFalse(settings.playSound)
        // Classic instant-quit is deliberately not carried over.
        XCTAssertFalse(settings.dockActionInstantQuit)

        // Second run is a no-op even if legacy changes.
        legacy.set(true, forKey: "CloseAll_PlaySound")
        XCTAssertEqual(SettingsMigration.migrateIfNeeded(from: legacy, to: dest), [])
    }

    func testMigratesFromMacAssistant() {
        let (legacy, legacyName) = freshDefaults()
        let (dest, destName) = freshDefaults()
        defer {
            legacy.removePersistentDomain(forName: legacyName)
            dest.removePersistentDomain(forName: destName)
        }
        legacy.set(["com.apple.finder", "com.apple.dt.Xcode"], forKey: "MacAssistant_WhitelistedBundleIDs")
        legacy.set(true, forKey: "MacAssistant_MenuBarStats")
        legacy.set(true, forKey: "MacAssistant_MigratedFromCloseAll")   // bookkeeping, not a setting
        dest.set(false, forKey: "MacCare_MenuBarStats")                  // already set in MacCare: keep it

        let migrated = SettingsMigration.migrateFromMacAssistant(legacy, to: dest)
        XCTAssertEqual(migrated, [SettingsManager.Keys.whitelistedBundleIDs])
        let settings = SettingsManager(defaults: dest)
        XCTAssertEqual(settings.whitelistedBundleIDs, ["com.apple.finder", "com.apple.dt.Xcode"])
        XCTAssertFalse(settings.menuBarStats)
        XCTAssertNil(dest.object(forKey: "MacCare_MigratedFromCloseAll"))
        XCTAssertEqual(SettingsMigration.migrateFromMacAssistant(legacy, to: dest), [], "runs once")
    }

    func testLegacyLogIsAdopted() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("log-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = dir.appendingPathComponent("MacAssistant/operations.log")
        let new = dir.appendingPathComponent("MacCare/operations.log")
        try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("2026-12-09T00:00:00Z\ttrash\t/x\n".utf8).write(to: old)
        OperationLog.adoptLegacyLog(from: old, to: new)
        XCTAssertEqual(OperationLog(fileURL: new).recentEntries().map(\.action), ["trash"])
    }

    func testDoesNotOverwriteExistingValues() {
        let (legacy, legacyName) = freshDefaults()
        let (dest, destName) = freshDefaults()
        defer {
            legacy.removePersistentDomain(forName: legacyName)
            dest.removePersistentDomain(forName: destName)
        }
        legacy.set(false, forKey: "CloseAll_ShowHUD")
        dest.set(true, forKey: SettingsManager.Keys.showHUD)
        SettingsMigration.migrateIfNeeded(from: legacy, to: dest)
        XCTAssertTrue(dest.bool(forKey: SettingsManager.Keys.showHUD))
    }

    func testFreshInstallDefaults() {
        let (dest, destName) = freshDefaults()
        defer { dest.removePersistentDomain(forName: destName) }
        let settings = SettingsManager(defaults: dest)
        XCTAssertEqual(settings.whitelistedBundleIDs, SettingsManager.defaultWhitelistedIDs)
        XCTAssertTrue(settings.playSound)
        XCTAssertTrue(settings.showHUD)
        XCTAssertFalse(settings.escalateToForceQuit, "never force-quit by default: it can lose unsaved work")
        XCTAssertFalse(settings.dockActionInstantQuit)
        XCTAssertFalse(settings.singleClickMenuBarQuits)
    }
}

final class ProcessRunnerTests: XCTestCase {
    func testCapturesOutputAndExitCode() async throws {
        let result = try await ProcessRunner.run("/bin/echo", ["hello world"])
        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.stdout, "hello world\n")

        let failing = try await ProcessRunner.run("/bin/ls", ["/definitely/not/here"])
        XCTAssertNotEqual(failing.exitCode, 0)
        XCTAssertFalse(failing.stderr.isEmpty)
    }

    func testArgumentsAreNotShellInterpreted() async throws {
        let result = try await ProcessRunner.run("/bin/echo", ["$(whoami); rm -rf /"])
        XCTAssertEqual(result.stdout, "$(whoami); rm -rf /\n")
    }

    func testTimeout() async throws {
        let result = try await ProcessRunner.run("/bin/sleep", ["10"], timeout: 0.5)
        XCTAssertTrue(result.timedOut)
        XCTAssertFalse(result.succeeded)
    }

    func testMissingExecutable() async {
        do {
            _ = try await ProcessRunner.run("/no/such/tool")
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? ProcessRunnerError, .executableNotFound("/no/such/tool"))
        }
    }

    func testAppleScriptQuoting() {
        XCTAssertEqual(PrivilegedRunner.appleScriptQuoted(#"say "hi" \ there"#), #""say \"hi\" \\ there""#)
    }
}

final class OperationLogAndTrashTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("MacCareLogTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testLogRoundTripNewestFirst() {
        let log = OperationLog(fileURL: dir.appendingPathComponent("logs/operations.log"))
        log.record("first", "a")
        log.record("second", "multi\nline\tdetail")
        let entries = log.recentEntries()
        XCTAssertEqual(entries.map(\.action), ["second", "first"])
        XCTAssertEqual(entries.first?.detail, "multi line detail")
    }

    func testTrashDryRunMeasuresAndRespectsGuard() throws {
        let caches = dir.appendingPathComponent("Caches")
        let junk = caches.appendingPathComponent("junk.bin")
        let keep = dir.appendingPathComponent("keep.txt")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 64 * 1024).write(to: junk)
        try Data("keep".utf8).write(to: keep)

        let log = OperationLog(fileURL: dir.appendingPathComponent("ops.log"))
        let service = TrashService(guardrail: PathGuard(allowedRoots: [caches]), log: log, dryRun: true)
        let outcome = service.trash([junk, keep])

        XCTAssertEqual(outcome.trashed.map(\.lastPathComponent), ["junk.bin"])
        XCTAssertGreaterThanOrEqual(outcome.bytesFreed, 64 * 1024)
        XCTAssertEqual(outcome.skipped.map { $0.url.lastPathComponent }, ["keep.txt"])
        // Dry run never touches disk.
        XCTAssertTrue(FileManager.default.fileExists(atPath: junk.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: keep.path))
        XCTAssertEqual(log.recentEntries().map(\.action), ["skip", "dry-run-trash"])
    }
}

final class SystemInfoTests: XCTestCase {
    func testReadsLiveStats() {
        let disk = SystemInfo.volumeSpace()
        XCTAssertNotNil(disk)
        XCTAssertGreaterThan(disk?.total ?? 0, 0)

        let mem = SystemInfo.memory()
        XCTAssertNotNil(mem)
        XCTAssertEqual(mem?.total, ProcessInfo.processInfo.physicalMemory)
        XCTAssertGreaterThan(mem?.used ?? 0, 0)

        XCTAssertGreaterThan(SystemInfo.uptime(), 0)
        XCTAssertFalse(SystemInfo.modelIdentifier.isEmpty)
    }

    func testUptimeFormatting() {
        XCTAssertEqual(SystemInfo.formatUptime(59 * 60), "59m")
        XCTAssertEqual(SystemInfo.formatUptime(3 * 3600 + 5 * 60), "3h 5m")
        XCTAssertEqual(SystemInfo.formatUptime(2 * 86_400 + 4 * 3600), "2d 4h")
    }

    func testAllocatedSizeOfDirectory() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SizeTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(repeating: 0xAB, count: 100_000).write(to: dir.appendingPathComponent("a"))
        try Data(repeating: 0xCD, count: 50_000).write(to: dir.appendingPathComponent("sub/b"))
        XCTAssertGreaterThanOrEqual(DiskUsage.allocatedSize(of: dir), 150_000)
    }
}
