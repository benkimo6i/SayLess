// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "SayLess",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "SayLess",
            path: "Sources/SayLess",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreImage"),
            ]
        ),
        .testTarget(
            name: "SayLessTests",
            dependencies: ["SayLess"],
            path: "Tests/SayLessTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
