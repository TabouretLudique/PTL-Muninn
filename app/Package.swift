// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PTLMuninn",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "PTLMuninn", path: "Sources/PTLMuninn")
    ]
)
