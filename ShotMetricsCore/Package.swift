// swift-tools-version: 6.0
import PackageDescription

// The app's logic, free of UI imports. It also builds for macOS so the tests run without a simulator.
let package = Package(
    name: "ShotMetricsCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "ShotMetricsCore", targets: ["ShotMetricsCore", "ShotMetricsMedia"])
    ],
    targets: [
        .target(name: "ShotMetricsCore"),
        // Reads sound from video files with AVFoundation.
        .target(name: "ShotMetricsMedia", dependencies: ["ShotMetricsCore"]),
        // Made-up range sounds with known times, for tests and the report. Not part of the app.
        .target(name: "SyntheticAudio", dependencies: ["ShotMetricsCore"]),
        .executableTarget(
            name: "shotmetrics-report", dependencies: ["ShotMetricsCore", "ShotMetricsMedia", "SyntheticAudio"]
        ),
        .testTarget(name: "ShotMetricsCoreTests", dependencies: ["ShotMetricsCore", "SyntheticAudio"]),
        .testTarget(
            name: "ShotMetricsMediaTests", dependencies: ["ShotMetricsCore", "ShotMetricsMedia", "SyntheticAudio"]
        )
    ],
    swiftLanguageModes: [.v6]
)
