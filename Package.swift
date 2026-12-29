// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "SnapDeck", platforms: [.macOS(.v14)], targets: [
    .target(name: "LoginPolicy"),
    .executableTarget(name: "SnapDeck", dependencies: ["LoginPolicy"]),
    .executableTarget(name: "SnapDeckLogin", dependencies: ["LoginPolicy"]),
    .testTarget(name: "SnapDeckTests", dependencies: ["SnapDeck","LoginPolicy"])
])
