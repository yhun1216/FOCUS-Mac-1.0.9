// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FOCUS-Mac",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FocusCore", targets: ["FocusCore"]),
        .executable(name: "FocusMac", targets: ["FocusMac"])
    ],
    targets: [
        .target(name: "FocusCore", path: "Sources/FocusCore"),
        .executableTarget(name: "FocusMac", dependencies: ["FocusCore"], path: "Sources/FocusMac"),
        .testTarget(name: "FocusCoreTests", dependencies: ["FocusCore"], path: "Tests/FocusCoreTests")
    ]
)
