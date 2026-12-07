// swift-tools-version:5.8
import PackageDescription

// The libraries below BTRender are pure Swift. Only BTRender, BTShell and the two apps import Metal or AppKit,
// so design, simulation and vehicle code can move to another platform unchanged.
// Scripts/build.sh builds the same modules with swiftc; SwiftPM 5.8 cannot load manifests with only the Command Line Tools.
let package = Package(
    name: "Breakthrough2",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Breakthrough2", targets: ["Breakthrough2"]),
        .executable(name: "breakthrough-2-workshop", targets: ["Workshop"]),
    ],
    targets: [
        // Maths, mesh construction, cameras and shared value types.
        .target(name: "BTCore"),
        // Fixed-step simulation: what moves, how fast and within which limits.
        .target(name: "BTSim", dependencies: ["BTCore"]),
        // The vehicle design document, its parameters and readouts, the parts catalogue and saved designs.
        .target(name: "BTDesign", dependencies: ["BTCore"]),
        // The proving ground, the workshop hall, the reference vehicle and how its parts articulate.
        .target(name: "BTScene", dependencies: ["BTCore"]),
        // Metal renderers. The shader source and material maps are copied into each app bundle by Scripts/build.sh.
        .target(name: "BTRender", dependencies: ["BTCore"], exclude: ["Shaders", "Materials"]),
        // Shared AppKit pieces: the input-collecting Metal view, the debug overlay and frame capture.
        .target(name: "BTShell", dependencies: ["BTCore", "BTRender"]),
        // The proving ground app.
        .executableTarget(name: "Breakthrough2", dependencies: ["BTCore", "BTSim", "BTScene", "BTRender", "BTShell"]),
        // The vehicle design workshop app.
        .executableTarget(name: "Workshop", dependencies: ["BTCore", "BTDesign", "BTScene", "BTRender", "BTShell"]),
    ]
)
