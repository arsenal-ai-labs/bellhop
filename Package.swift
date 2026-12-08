// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BellHop",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "BellHopCore", path: "Sources/BellHopCore"),
        .executableTarget(
            name: "BellHop",
            dependencies: ["BellHopCore"],
            path: "Sources/BellHop",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(name: "BellHopCoreTests", dependencies: ["BellHopCore"], path: "Tests/BellHopCoreTests"),
    ]
)
