// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EnvManager",
    platforms: [.macOS(.v13)],
    products: [.library(name: "EnvCore", targets: ["EnvCore"])],
    targets: [
        .target(name: "EnvCore"),
        .executableTarget(name: "EnvManager", dependencies: ["EnvCore"]),
        .testTarget(name: "EnvCoreTests", dependencies: ["EnvCore"]),
        .testTarget(name: "EnvManagerTests", dependencies: ["EnvManager"]),
    ]
)
