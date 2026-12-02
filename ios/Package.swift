// swift-tools-version: 6.0
import PackageDescription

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
            name: "MobileMCP"
        ),
        .testTarget(
            name: "MobileMCPTests",
            dependencies: ["MobileMCP"]
        )
    ]
)
