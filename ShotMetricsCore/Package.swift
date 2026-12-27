// swift-tools-version: 6.0
import PackageDescription

// The app's logic, free of UI imports. It also builds for macOS so the tests run without a simulator.
let package = Package(
    name: "ShotMetricsCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "ShotMetricsCore", targets: ["ShotMetricsCore"])
    ],
    targets: [
        .target(name: "ShotMetricsCore"),
        .testTarget(name: "ShotMetricsCoreTests", dependencies: ["ShotMetricsCore"])
    ],
    swiftLanguageModes: [.v6]
)
