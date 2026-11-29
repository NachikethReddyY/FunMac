// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FunMac",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FunMacCore", targets: ["FunMacCore"]),
        .executable(name: "FunMac", targets: ["FunMac"]),
    ],
    targets: [
        .target(name: "FunMacCore"),
        .executableTarget(name: "FunMac", dependencies: ["FunMacCore"]),
        .testTarget(name: "FunMacCoreTests", dependencies: ["FunMacCore"]),
    ]
)
