// swift-tools-version:6.0
import PackageDescription

let swift5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "TerminalH",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TerminalH", targets: ["TerminalH"])
    ],
    targets: [
        .binaryTarget(name: "GhosttyVt", path: "vendor/GhosttyVt.xcframework"),
        .target(name: "TerminalCore", swiftSettings: swift5),
        .target(name: "TerminalPty"),
        .target(
            name: "TerminalEngine",
            dependencies: ["TerminalCore", "TerminalPty", "GhosttyVt"],
            swiftSettings: swift5,
            linkerSettings: [.linkedLibrary("c++")]),
        .target(name: "TerminalUI", dependencies: ["TerminalCore", "TerminalEngine"], swiftSettings: swift5),
        .executableTarget(
            name: "TerminalH",
            dependencies: ["TerminalCore", "TerminalEngine", "TerminalUI"],
            swiftSettings: swift5),
        .testTarget(name: "TerminalCoreTests", dependencies: ["TerminalCore"], swiftSettings: swift5),
        .testTarget(
            name: "TerminalEngineTests", dependencies: ["TerminalEngine", "TerminalCore"], swiftSettings: swift5),
    ]
)
