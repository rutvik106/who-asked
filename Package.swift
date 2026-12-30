// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WhoAsked",
    platforms: [.macOS("14.4")],
    targets: [
        .target(name: "WhoAskedCore"),
        .executableTarget(name: "WhoAsked", dependencies: ["WhoAskedCore"]),
        .testTarget(name: "WhoAskedCoreTests", dependencies: ["WhoAskedCore"]),
    ]
)
