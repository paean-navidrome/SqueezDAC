// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "LDACSwitch",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "LDACSwitchKit"),
        .executableTarget(name: "LDACSwitch", dependencies: ["LDACSwitchKit"]),
        .testTarget(name: "LDACSwitchKitTests", dependencies: ["LDACSwitchKit"]),
    ],
    swiftLanguageModes: [.v5]
)
