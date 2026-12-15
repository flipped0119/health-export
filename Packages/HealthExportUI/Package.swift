// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HealthExportUI",
    defaultLocalization: "zh-Hans",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
        .watchOS(.v11),
    ],
    products: [
        .library(name: "HealthExportUI", targets: ["HealthExportUI"]),
    ],
    dependencies: [
        .package(path: "../HealthExportCore"),
    ],
    targets: [
        .target(
            name: "HealthExportUI",
            dependencies: [.product(name: "HealthExportCore", package: "HealthExportCore")]
        ),
        .testTarget(
            name: "HealthExportUITests",
            dependencies: ["HealthExportUI"]
        ),
    ]
)
