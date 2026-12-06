// swift-tools-version: 6.0
import PackageDescription

// Root manifest so the package can be added by URL with Swift Package Manager.
// The sources live in ios/; ios/Package.swift is kept for local development there.

let package = Package(
    name: "MobileMCP",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "MobileMCP",
            targets: ["MobileMCP"]
        )
    ],
    targets: [
        .target(
            name: "MobileMCP",
            path: "ios/Sources/MobileMCP"
        ),
        .testTarget(
            name: "MobileMCPTests",
            dependencies: ["MobileMCP"],
            path: "ios/Tests/MobileMCPTests"
        )
    ]
)
