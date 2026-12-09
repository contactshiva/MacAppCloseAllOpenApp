// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacCare",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MacCare", targets: ["MacCare"])
    ],
    targets: [
        // UI-free, unit-tested logic: settings, process running, safety guards, system info.
        .target(
            name: "MacCareCore",
            path: "Sources/MacCareCore"
        ),
        // The AppKit/SwiftUI application (menu bar + main window + CLI flags).
        .executableTarget(
            name: "MacCare",
            dependencies: ["MacCareCore"],
            path: "Sources/MacCare"
        ),
        .testTarget(
            name: "MacCareCoreTests",
            dependencies: ["MacCareCore"],
            path: "Tests/MacCareCoreTests"
        )
    ]
)
