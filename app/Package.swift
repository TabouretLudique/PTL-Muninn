// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PTLMuninn",
    platforms: [.macOS(.v14)],
    targets: [
        // Sparkle, the updater of many Mac apps (sparkle-project.org): finds a newer PTL
        // Muninn, checks its EdDSA signature and installs it (decision 47). app/build.sh
        // downloads it first, pinned in packaging/deps.env, and checks its SHA-256.
        .binaryTarget(name: "Sparkle", path: "build/cache/sparkle/Sparkle.xcframework"),
        .executableTarget(
            name: "PTLMuninn", dependencies: ["Sparkle"], path: "Sources/PTLMuninn",
            // In the app, Sparkle.framework sits in Contents/Frameworks; in .build, beside
            // the program (for the pictures and the trials run from there).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                                           "-Xlinker", "-rpath", "-Xlinker", "@executable_path"])]),
        // The card watcher: opens the window when a memory card goes in (Contents/MacOS/muninn-cards).
        .executableTarget(name: "MuninnCards", path: "Sources/MuninnCards"),
    ]
)
