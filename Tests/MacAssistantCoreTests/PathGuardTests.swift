import XCTest
@testable import MacAssistantCore

final class PathGuardTests: XCTestCase {
    var root: URL!
    var allowed: URL!
    var outside: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("PathGuardTests-\(UUID().uuidString)")
        allowed = root.appendingPathComponent("Caches")
        outside = root.appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: allowed.appendingPathComponent("app"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testAllowsChildOfRoot() throws {
        let guardrail = PathGuard(allowedRoots: [allowed])
        XCTAssertNoThrow(try guardrail.validate(allowed.appendingPathComponent("app")))
        XCTAssertNoThrow(try guardrail.validate(allowed.appendingPathComponent("app/file.cache")))
    }

    func testRefusesRootItself() {
        let guardrail = PathGuard(allowedRoots: [allowed])
        XCTAssertThrowsError(try guardrail.validate(allowed)) { error in
            guard case PathGuardError.isAllowedRootItself = error else { return XCTFail("\(error)") }
        }
    }

    func testRefusesDotDotEscape() {
        let guardrail = PathGuard(allowedRoots: [allowed])
        let escape = URL(fileURLWithPath: allowed.path + "/app/../../Documents")
        XCTAssertThrowsError(try guardrail.validate(escape)) { error in
            guard case PathGuardError.outsideAllowedRoots = error else { return XCTFail("\(error)") }
        }
    }

    func testRefusesSiblingWithSharedPrefix() throws {
        // "Caches-old" starts with "Caches" but is not inside it.
        let sibling = root.appendingPathComponent("Caches-old")
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        XCTAssertFalse(PathGuard(allowedRoots: [allowed]).isAllowed(sibling.appendingPathComponent("x")))
    }

    func testRefusesSymlinkedParentThatEscapes() throws {
        let link = allowed.appendingPathComponent("sneaky")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        let guardrail = PathGuard(allowedRoots: [allowed])
        // Something *through* the link resolves into Documents → refused.
        XCTAssertFalse(guardrail.isAllowed(link.appendingPathComponent("important.txt")))
        // The link itself lives inside the root → removing the link (not its target) is fine.
        XCTAssertTrue(guardrail.isAllowed(link))
    }

    func testRefusesProtectedSystemPaths() {
        let guardrail = PathGuard(allowedRoots: [URL(fileURLWithPath: "/")])
        for path in ["/System/Library/CoreServices", "/usr/bin/swift", "/bin/ls", "/private/var/db/foo"] {
            XCTAssertThrowsError(try guardrail.validate(URL(fileURLWithPath: path)), path) { error in
                guard case PathGuardError.protectedSystemPath = error else { return XCTFail("\(path): \(error)") }
            }
        }
    }

    func testExactItemsAllowOnlyThemselves() throws {
        let guardrail = PathGuard(allowedRoots: [], allowedItems: [allowed])
        XCTAssertTrue(guardrail.isAllowed(allowed))
        XCTAssertFalse(guardrail.isAllowed(allowed.appendingPathComponent("app")))
        XCTAssertFalse(guardrail.isAllowed(root))
        XCTAssertFalse(guardrail.isAllowed(outside))
    }

    func testRefusesNonFileURL() {
        let guardrail = PathGuard(allowedRoots: [allowed])
        XCTAssertFalse(guardrail.isAllowed(URL(string: "https://example.com/Caches/x")!))
    }

    func testDefaultRootsCoverUserCachesOnly() {
        let home = URL(fileURLWithPath: "/Users/tester")
        let guardrail = PathGuard.defaultUserRoots(home: home)
        XCTAssertTrue(guardrail.isAllowed(home.appendingPathComponent("Library/Caches/com.example")))
        XCTAssertTrue(guardrail.isAllowed(home.appendingPathComponent("Library/Developer/Xcode/DerivedData/App-abc")))
        XCTAssertFalse(guardrail.isAllowed(home.appendingPathComponent("Documents/thesis.pdf")))
        XCTAssertFalse(guardrail.isAllowed(home.appendingPathComponent("Library/Preferences/com.example.plist")))
    }
}
