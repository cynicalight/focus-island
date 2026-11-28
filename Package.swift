// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FocusIsland",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "FocusIslandCore",
            path: "Sources/FocusIslandCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "FocusIsland",
            dependencies: ["FocusIslandCore"],
            path: "Sources/FocusIsland",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "FocusIslandCoreTests",
            dependencies: ["FocusIslandCore"],
            path: "Tests/FocusIslandCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
