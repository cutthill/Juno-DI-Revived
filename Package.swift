// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "JunoDiEditor",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "JunoDiEditor", targets: ["JunoDiEditor"]),
        .library(name: "JunoCore", targets: ["JunoCore"])
    ],
    targets: [
        .target(
            name: "JunoCore",
            path: "Sources/JunoCore"
        ),
        .executableTarget(
            name: "JunoDiEditor",
            dependencies: ["JunoCore"],
            path: "Sources/JunoDiEditor"
        ),
        .testTarget(
            name: "JunoCoreTests",
            dependencies: ["JunoCore"],
            path: "Tests/JunoCoreTests"
        )
    ]
)
