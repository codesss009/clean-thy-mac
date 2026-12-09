// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CleanThyMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CleanThyMacCore",
            targets: ["CleanThyMacCore"]
        ),
        .executable(
            name: "CleanThyMac",
            targets: ["CleanThyMac"]
        )
    ],
    targets: [
        .target(
            name: "CleanThyMacCore",
            path: "Sources/CleanThyMacCore"
        ),
        .executableTarget(
            name: "CleanThyMac",
            dependencies: ["CleanThyMacCore"],
            path: "Sources/CleanThyMac"
        ),
        .testTarget(
            name: "CleanThyMacTests",
            dependencies: ["CleanThyMacCore"],
            path: "Sources/CleanThyMacTests"
        )
    ]
)
