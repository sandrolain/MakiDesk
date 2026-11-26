// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MakiBLE",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "MakiDeskBLE", targets: ["MakiDeskBLE"]),
    ],
    targets: [
        .executableTarget(
            name: "MakiDeskBLE",
            path: "Sources/MakiDeskBLE",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreBluetooth"),
            ]
        ),
    ]
)
