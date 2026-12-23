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
        .target(name: "SystemProbe", swiftSettings: swift5, linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "DataFormats", swiftSettings: swift5),
        .target(
            name: "TerminalEngine",
            dependencies: ["TerminalCore", "TerminalPty", "SystemProbe", "GhosttyVt"],
            swiftSettings: swift5,
            linkerSettings: [.linkedLibrary("c++")]),
        .target(name: "TerminalPanels", dependencies: ["TerminalCore", "SystemProbe"], swiftSettings: swift5),
        .target(
            name: "TerminalViewers", dependencies: ["TerminalCore", "DataFormats"], swiftSettings: swift5,
            linkerSettings: [.linkedFramework("PDFKit")]),
        .target(
            name: "TerminalUI",
            dependencies: ["TerminalCore", "TerminalEngine", "TerminalPanels", "TerminalViewers", "SystemProbe"],
            swiftSettings: swift5),
        .executableTarget(
            name: "TerminalH",
            dependencies: ["TerminalCore", "TerminalEngine", "TerminalUI"],
            swiftSettings: swift5),
        .testTarget(name: "TerminalCoreTests", dependencies: ["TerminalCore"], swiftSettings: swift5),
        .testTarget(name: "SystemProbeTests", dependencies: ["SystemProbe"], swiftSettings: swift5),
        .testTarget(name: "DataFormatsTests", dependencies: ["DataFormats"], swiftSettings: swift5),
        .testTarget(name: "TerminalPanelsTests", dependencies: ["TerminalPanels"], swiftSettings: swift5),
        .testTarget(name: "TerminalViewersTests", dependencies: ["TerminalViewers"], swiftSettings: swift5),
        .testTarget(
            name: "TerminalUITests", dependencies: ["TerminalUI", "TerminalEngine", "TerminalCore"], swiftSettings: swift5),
        .testTarget(
            name: "TerminalEngineTests", dependencies: ["TerminalEngine", "TerminalCore", "SystemProbe"], swiftSettings: swift5),
    ]
)
