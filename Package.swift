// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MetalSprocketsGaussianSplats",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
        .visionOS(.v26)
    ],
    products: [
        .library(
            name: "Splats",
            targets: ["Splats"]
        ),
        .library(
            name: "MetalSprocketsGaussianSplats",
            targets: ["MetalSprocketsGaussianSplats"]
        ),
        .library(
            name: "MetalSprocketsGaussianSplatsDebug",
            targets: ["MetalSprocketsGaussianSplatsDebug"]
        ),
        .executable(
            name: "metalsprockets-gaussian-splat",
            targets: ["metalsprockets-gaussian-splat"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-collections", from: "1.7.6"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
        .package(url: "https://github.com/schwa/MetalCompilerPlugin", .upToNextMinor(from: "0.4.1")),
        .package(url: "https://github.com/schwa/MetalSprockets", .upToNextMinor(from: "0.3.10")),
        .package(url: "https://github.com/schwa/GeometryLite3D", .upToNextMinor(from: "0.3.0")),
        .package(url: "https://github.com/schwa/SwiftZipReader", .upToNextMinor(from: "0.0.3")),
        .package(url: "https://github.com/schwa/GoldenImage", .upToNextMinor(from: "0.1.7")),
        .package(url: "https://github.com/schwa/MetalSupport", .upToNextMinor(from: "1.0.7")),
        .package(url: "https://github.com/swiftlang/swift-docc-plugin", from: "1.5.0"),
        .package(url: "https://github.com/facebook/zstd", from: "1.5.7"),
        .package(url: "https://github.com/schwa/SwiftPLY", .upToNextMinor(from: "0.0.1"))
    ],
    targets: [
        .target(
            name: "Splats",
            dependencies: [
                "MetalSprocketsGaussianSplatShaders",
                .product(name: "MetalSprockets", package: "MetalSprockets"),
                .product(name: "GeometryLite3D", package: "GeometryLite3D"),
                "SwiftZipReader",
                .product(name: "MetalCompilerPluginSupport", package: "MetalCompilerPlugin"),
                .product(name: "libzstd", package: "zstd"),
                .product(name: "SwiftPLY", package: "SwiftPLY")
            ],
            resources: [
                .copy("Empty.txt")
            ]
        ),
        .target(
            name: "MetalSprocketsGaussianSplats",
            dependencies: [
                "Splats",
                "MetalSprocketsGaussianSplatShaders",
                .product(name: "MetalSupport", package: "MetalSupport"),
                .product(name: "MetalSprockets", package: "MetalSprockets"),
                .product(name: "MetalSprocketsSupport", package: "MetalSprockets"),
                .product(name: "MetalCompilerPluginSupport", package: "MetalCompilerPlugin"),
                .product(name: "MetalSprocketsUI", package: "MetalSprockets"),
                .product(name: "Collections", package: "swift-collections"),
                .product(name: "GeometryLite3D", package: "GeometryLite3D"),
                .product(name: "SwiftPLY", package: "SwiftPLY")
            ],
            resources: [
                .process("Resources/LDR_RGBA_0.png")
            ]
        ),
        .target(
            name: "MetalSprocketsGaussianSplatsDebug",
            dependencies: [
                "MetalSprocketsGaussianSplats",
                "MetalSprocketsGaussianSplatShaders",
                "Splats",
                "MetalSprocketsGaussianSplatsDebugShaders",
                .product(name: "MetalSprockets", package: "MetalSprockets"),
                .product(name: "MetalSprocketsSupport", package: "MetalSprockets"),
                .product(name: "MetalCompilerPluginSupport", package: "MetalCompilerPlugin")
            ],
            resources: [.copy("Empty.txt")]
        ),
        .target(
            name: "MetalSprocketsGaussianSplatShaders",
            dependencies: [
                .product(name: "MetalSprocketsShaders", package: "MetalSprockets")
            ],
            exclude: ["Metal"],
            cSettings: [
                .define("METAL_COMPILER_PLUGIN_DEBUG", .when(configuration: .debug))
            ],
            plugins: [
                .plugin(name: "MetalCompilerPlugin", package: "MetalCompilerPlugin")
            ]
        ),
        .target(
            name: "MetalSprocketsGaussianSplatsDebugShaders",
            dependencies: [
                "MetalSprocketsGaussianSplatShaders",
                .product(name: "MetalSprocketsShaders", package: "MetalSprockets")
            ],
            exclude: ["Metal"],
            cSettings: [
                .define("METAL_COMPILER_PLUGIN_DEBUG", .when(configuration: .debug))
            ],
            plugins: [
                .plugin(name: "MetalCompilerPlugin", package: "MetalCompilerPlugin")
            ]
        ),
        .executableTarget(
            name: "metalsprockets-gaussian-splat",
            dependencies: [
                "MetalSprocketsGaussianSplats",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "MetalSupport", package: "MetalSupport"),
                .product(name: "MetalSprockets", package: "MetalSprockets"),
                .product(name: "GeometryLite3D", package: "GeometryLite3D")
            ]
        ),
        .testTarget(
            name: "MetalSprocketsGaussianSplatsTests",
            dependencies: [
                "MetalSprocketsGaussianSplats",
                "MetalSprocketsGaussianSplatShaders",
                "GoldenImage"
            ],
            resources: [
                .copy("Fixtures"),
                .copy("Golden Images")
            ]
        ),
        .testTarget(
            name: "SplatsTests",
            dependencies: [
                "Splats",
                "MetalSprocketsGaussianSplatShaders",
                .product(name: "GeometryLite3D", package: "GeometryLite3D")
            ],
            resources: [.copy("Fixtures")]
        )
    ]
)
