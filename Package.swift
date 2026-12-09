// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacAssistant",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MacAssistant", targets: ["MacAssistant"])
    ],
    targets: [
        // UI-free, unit-tested logic: settings, process running, safety guards, system info.
        .target(
            name: "MacAssistantCore",
            path: "Sources/MacAssistantCore"
        ),
        // The AppKit/SwiftUI application (menu bar + main window + CLI flags).
        .executableTarget(
            name: "MacAssistant",
            dependencies: ["MacAssistantCore"],
            path: "Sources/MacAssistant"
        ),
        .testTarget(
            name: "MacAssistantCoreTests",
            dependencies: ["MacAssistantCore"],
            path: "Tests/MacAssistantCoreTests"
        )
    ]
)
