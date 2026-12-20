// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AIRaceKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "AIRaceCore", targets: ["AIRaceCore"]),
        .library(name: "AIRaceUI", targets: ["AIRaceUI"]),
    ],
    targets: [
        .target(name: "AIRaceCore", resources: [.process("Resources")]),
        .target(name: "AIRaceUI", dependencies: ["AIRaceCore"]),
        .testTarget(name: "AIRaceCoreTests", dependencies: ["AIRaceCore"]),
        .testTarget(name: "AIRaceUITests", dependencies: ["AIRaceUI", "AIRaceCore"]),
    ]
)
