// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SweetEmoji",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "SweetEmoji"),
        .testTarget(name: "SweetEmojiTests", dependencies: ["SweetEmoji"])
    ]
)
