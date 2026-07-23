// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "BreezeBuddy",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "BreezeBuddy", targets: ["BreezeBuddy"])
    ],
    targets: [
        .executableTarget(
            name: "BreezeBuddy",
            path: "Sources/BreezeBuddy"
        )
    ]
)
