// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bregda",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "BregdaCore", targets: ["BregdaCore"]),
        .executable(name: "Bregda", targets: ["BregdaApp"]),
    ],
    targets: [
        .target(
            name: "BregdaCore",
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency"),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
            ]
        ),
        .executableTarget(
            name: "BregdaApp",
            dependencies: ["BregdaCore"],
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency"),
            ],
            linkerSettings: [
                .linkedFramework("Carbon"),
            ]
        ),
        .testTarget(
            name: "BregdaCoreTests",
            dependencies: ["BregdaCore"],
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency"),
            ]
        ),
    ]
)
