// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FontDesk",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "FontDesk", path: "Sources/FontDesk")
    ]
)
