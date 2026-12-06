// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MakiHomebrew",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "MakiDeskHomebrew", targets: ["MakiDeskHomebrew"]),
    ],
    dependencies: [
        .package(path: "../Packages/MakiShared"),
    ],
    targets: [
        .target(
            name: "MakiHomebrewCore",
            dependencies: [
                .product(name: "MakiShared", package: "MakiShared"),
            ]
        ),
        .executableTarget(
            name: "MakiDeskHomebrew",
            dependencies: ["MakiHomebrewCore", .product(name: "MakiShared", package: "MakiShared")],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(
            name: "MakiHomebrewCoreTests",
            dependencies: ["MakiHomebrewCore"]
        ),
    ]
)
