// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ResourceBar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "ResourceBar"),
        .testTarget(name: "ResourceBarTests", dependencies: ["ResourceBar"]),
    ]
)
