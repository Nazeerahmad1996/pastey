// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Pastey",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Pastey", targets: ["Pastey"])
    ],
    targets: [
        .executableTarget(
            name: "Pastey",
            path: "Sources/Pastey",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(name: "PasteyTests", dependencies: ["Pastey"], path: "Tests/PasteyTests")
    ]
)
