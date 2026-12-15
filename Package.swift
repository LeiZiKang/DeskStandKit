// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DeskStandKit",
    platforms: [
        .iOS(.v26),
        .macOS(.v26)
    ],
    products: [
        .library(name: "DeskStandKit", targets: ["DeskStandKit"])
    ],
    targets: [
        .target(
            name: "DeskStandKit",
            path: "Sources/DeskStandKit"
        ),
        .testTarget(
            name: "DeskStandKitTests",
            dependencies: ["DeskStandKit"],
            path: "Tests/DeskStandKitTests"
        )
    ]
)
