// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cullio",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CullioCore"),
        .executableTarget(name: "Cullio", dependencies: ["CullioCore"]),
        .testTarget(name: "CullioCoreTests", dependencies: ["CullioCore"]),
    ]
)
