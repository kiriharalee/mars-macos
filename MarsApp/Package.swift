// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MarsApp",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "MarsApp", targets: ["MarsApp"])
    ],
    targets: [
        .executableTarget(
            name: "MarsApp",
            path: "Sources/MarsApp",
            swiftSettings: [
                .unsafeFlags(["-O", "-whole-module-optimization", "-cross-module-optimization"], .when(configuration: .release))
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("WebKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("UniformTypeIdentifiers"),
                .unsafeFlags(["-Xlinker", "-dead_strip"], .when(configuration: .release))
            ]
        )
    ]
)
