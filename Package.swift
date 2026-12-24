// swift-tools-version: 6.2
import PackageDescription

// Cheeks* modules come from https://github.com/sz-ws/cheeks (Apache-2.0, see LICENSES/).
let package = Package(
    name: "MacBar",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "CheeksModel"),
        .target(name: "CheeksBar", dependencies: ["CheeksModel"]),
        .target(name: "CheeksSwitches", dependencies: ["CheeksModel"]),
        .target(name: "CheeksTidy", dependencies: ["CheeksModel", "CheeksSwitches"]),
        .target(name: "MacBarCore", dependencies: ["CheeksModel"]),
        .executableTarget(
            name: "MacBar", dependencies: ["CheeksModel", "CheeksBar", "CheeksSwitches", "CheeksTidy", "MacBarCore"]),
        .testTarget(name: "MacBarCoreTests", dependencies: ["MacBarCore", "CheeksModel"]),
        .testTarget(name: "CheeksModelTests", dependencies: ["CheeksModel"]),
        .testTarget(name: "CheeksBarTests", dependencies: ["CheeksBar"]),
        .testTarget(name: "CheeksSwitchesTests", dependencies: ["CheeksSwitches"]),
        .testTarget(name: "CheeksTidyTests", dependencies: ["CheeksTidy"]),
    ]
)
