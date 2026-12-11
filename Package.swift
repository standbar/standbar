// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Standbar",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Standbar", path: "Sources/Standbar")
    ]
)
