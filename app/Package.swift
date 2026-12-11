// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PTLMuninn",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "PTLMuninn", path: "Sources/PTLMuninn"),
        // The card watcher: opens the window when a memory card goes in (Contents/MacOS/muninn-cards).
        .executableTarget(name: "MuninnCards", path: "Sources/MuninnCards"),
    ]
)
