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
        .target(
            name: "MarsCore",
            path: "Sources/MarsCore",
            swiftSettings: [
                .unsafeFlags(["-O", "-whole-module-optimization", "-cross-module-optimization"], .when(configuration: .release))
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreText")
            ]
        ),
        .executableTarget(
            name: "MarsApp",
            dependencies: ["MarsCore"],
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
        ),
        .testTarget(
            name: "MarsCoreTests",
            dependencies: ["MarsCore"],
            path: "Tests/MarsCoreTests",
            swiftSettings: [
                .unsafeFlags(["-plugin-path", "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"])
            ]
        )
    ]
)
