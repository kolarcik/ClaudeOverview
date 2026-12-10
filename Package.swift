// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ClaudeOverview",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "ClaudeOverview", path: "Sources/ClaudeOverview")
    ]
)
