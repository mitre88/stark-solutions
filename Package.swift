// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "StarkSolutions",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "StarkSolutions", targets: ["StarkSolutions"]),
        .library(name: "StarkCore", targets: ["StarkCore"])
    ],
    targets: [
        .target(name: "StarkCore"),
        .executableTarget(name: "StarkSolutions", dependencies: ["StarkCore"]),
        .testTarget(name: "StarkCoreTests", dependencies: ["StarkCore"]),
        .testTarget(name: "StarkSolutionsTests", dependencies: ["StarkSolutions", "StarkCore"])
    ]
)
