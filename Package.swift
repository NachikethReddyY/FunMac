// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FunMac",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FunMacCore", targets: ["FunMacCore"]),
        .executable(name: "FunMac", targets: ["FunMac"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.0"),
    ],
    targets: [
        .target(name: "FunMacCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .executableTarget(name: "FunMac", dependencies: ["FunMacCore"]),
        .testTarget(name: "FunMacCoreTests", dependencies: ["FunMacCore"]),
    ]
)
