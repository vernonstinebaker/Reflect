// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Reflect",
    platforms: [
        .macOS(.v27),
        .iOS(.v27)
    ],
    targets: [
        .executableTarget(
            name: "Reflect",
            path: "Sources/App"
        ),
        .testTarget(
            name: "CoreTests",
            dependencies: ["Reflect"],
            path: "Tests/CoreTests"
        )
    ]
)
