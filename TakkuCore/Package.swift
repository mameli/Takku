// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TakkuCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "TakkuCore", targets: ["TakkuCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mameli/TranscriptCore.git", from: "0.1.1"),
    ],
    targets: [
        .target(name: "TakkuCore", dependencies: ["TranscriptCore"]),
        .testTarget(name: "TakkuCoreTests", dependencies: ["TakkuCore"]),
    ]
)
