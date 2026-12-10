// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DeskStandKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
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
