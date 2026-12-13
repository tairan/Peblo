// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PebloCore",
    platforms: [.macOS(.v13)],
    products: [.library(name: "PebloCore", targets: ["PebloCore"])],
    targets: [.target(name: "PebloCore"), .testTarget(name: "PebloCoreTests", dependencies: ["PebloCore"])]
)
