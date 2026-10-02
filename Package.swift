// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Reflect",
    platforms: [
        .macOS(.v27),
        .iOS(.v27)
    ],
    products: [
        .library(name: "Reflect", targets: ["Reflect"])
    ],
    targets: [
        .target(
            name: "Reflect",
            path: "Sources/Reflect"
        ),
        .executableTarget(
            name: "ReflectApp",
            dependencies: ["Reflect"],
            path: "Sources/App"
        ),
        .executableTarget(
            name: "ReflectCLI",
            dependencies: ["Reflect"],
            path: "Sources/ReflectCLI"
        ),
        .testTarget(
            name: "CoreTests",
            dependencies: ["Reflect"],
            path: "Tests/CoreTests"
        )
    ]
)
