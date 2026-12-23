// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Sommelier", platforms: [.macOS(.v26)],
  targets: [
    .target(name: "SommelierCore"),
    .executableTarget(name: "Sommelier", dependencies: ["SommelierCore"]),
    .executableTarget(name: "som", dependencies: ["SommelierCore"]),
    .testTarget(name: "SommelierCoreTests", dependencies: ["SommelierCore"]),
  ])
