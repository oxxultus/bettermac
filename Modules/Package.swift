// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BetterMacModules",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BetterMacDomain", targets: ["BetterMacDomain"]),
        .library(name: "BetterMacApplication", targets: ["BetterMacApplication"])
    ],
    targets: [
        .target(name: "BetterMacDomain"),
        .target(name: "BetterMacApplication", dependencies: ["BetterMacDomain"]),
        .testTarget(name: "BetterMacTests", dependencies: ["BetterMacApplication", "BetterMacDomain"])
    ]
)
