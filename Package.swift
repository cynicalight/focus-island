// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FocusIsland",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(
            name: "FocusIslandCore",
            path: "Sources/FocusIslandCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "FocusIsland",
            dependencies: ["FocusIslandCore", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/FocusIsland",
            swiftSettings: [.swiftLanguageMode(.v5)],
            // build.sh embeds Sparkle.framework in Contents/Frameworks.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "FocusIslandCoreTests",
            dependencies: ["FocusIslandCore"],
            path: "Tests/FocusIslandCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
