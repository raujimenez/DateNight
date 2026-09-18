// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DateNightCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DateNightCore",
            targets: ["DateNightCore"]
        )
    ],
    targets: [
        .target(
            name: "DateNightCore"
        ),
        .testTarget(
            name: "DateNightCoreTests",
            dependencies: ["DateNightCore"]
        )
    ]
)
