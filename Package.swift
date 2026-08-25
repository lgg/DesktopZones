// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "DesktopZones",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "DesktopZones", targets: ["DesktopZones"]),
    ],
    targets: [
        .executableTarget(
            name: "DesktopZones",
            path: "Sources/DesktopZones"
        ),
    ]
)
