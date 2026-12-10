// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HealthExportCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
        .watchOS(.v11),
    ],
    products: [
        .library(
            name: "HealthExportCore",
            targets: ["HealthExportCore"]
        ),
    ],
    targets: [
        .target(
            name: "HealthExportCore"
        ),
        .testTarget(
            name: "HealthExportCoreTests",
            dependencies: ["HealthExportCore"]
        ),
    ]
)
