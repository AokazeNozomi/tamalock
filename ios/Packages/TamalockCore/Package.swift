// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TamalockCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "TamalockCore",
            targets: ["TamalockCore"]
        ),
        .library(
            name: "TamalockGlassUI",
            targets: ["TamalockGlassUI"]
        ),
        .library(
            name: "TamalockAppleBridge",
            targets: ["TamalockAppleBridge"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/tsolomko/SWCompression.git", from: "4.8.6"),
        .package(url: "https://github.com/abbeycode/UnrarKit.git", branch: "v2.11")
    ],
    targets: [
        .target(
            name: "CArgon2",
            path: "Sources/CArgon2",
            publicHeadersPath: "include"
        ),
        .target(
            name: "TamalockCore",
            dependencies: [
                "CArgon2"
            ],
            resources: [
                .copy("PrivacyInfo.xcprivacy")
            ]
        ),
        .target(
            name: "TamalockGlassUI",
            dependencies: ["TamalockCore"]
        ),
        .target(
            name: "TamalockAppleBridge",
            dependencies: [
                "TamalockCore",
                .product(name: "SWCompression", package: "SWCompression"),
                .product(name: "UnrarKit", package: "UnrarKit")
            ]
        ),
        .testTarget(
            name: "TamalockCoreTests",
            dependencies: ["CArgon2", "TamalockCore", "TamalockGlassUI", "TamalockAppleBridge"]
        )
    ]
)
