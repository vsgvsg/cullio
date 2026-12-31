// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Cullio",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "CullioCore"),
        .executableTarget(name: "Cullio", dependencies: ["CullioCore"]),
        .testTarget(name: "CullioCoreTests", dependencies: ["CullioCore"]),
        .testTarget(name: "CullioTests", dependencies: ["Cullio"]),
    ]
)
