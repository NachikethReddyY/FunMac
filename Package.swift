// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UltraMac",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "UltraMacCore", targets: ["UltraMacCore"]),
        .executable(name: "UltraMac", targets: ["UltraMac"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.0"),
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.5"),
    ],
    targets: [
        .target(name: "UltraMacCore", dependencies: [
            .product(name: "GRDB", package: "GRDB.swift"),
            .product(name: "FluidAudio", package: "FluidAudio"),
            "llama",
        ]),
        // llama.cpp, which runs the S1-mini cleanup model.
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b10809/llama-b10809-xcframework.zip",
            checksum: "d6813b3b6c73728a19f0bc0d1d7cea04ccdb07f9583c1d930c0b38af2377606d"
        ),
        .executableTarget(name: "UltraMac", dependencies: ["UltraMacCore"]),
        .testTarget(name: "UltraMacCoreTests", dependencies: ["UltraMacCore"]),
    ]
)
