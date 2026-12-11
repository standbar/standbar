// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DeskControl",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "DeskControl", path: "Sources/DeskControl")
    ]
)
