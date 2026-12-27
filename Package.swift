// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "clamshellctl",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "ClamshellCore"),
        .executableTarget(name: "clamshellctl", dependencies: ["ClamshellCore"]),
        .testTarget(name: "ClamshellCoreTests", dependencies: ["ClamshellCore"]),
    ],
    swiftLanguageModes: [.v5]
)
