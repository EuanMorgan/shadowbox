// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ShadowboxCore",
    products: [
        .library(name: "ShadowboxCore", targets: ["ShadowboxCore"])
    ],
    targets: [
        .target(name: "ShadowboxCore"),
        .testTarget(
            name: "ShadowboxCoreTests",
            dependencies: ["ShadowboxCore"]
        )
    ]
)
