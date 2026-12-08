// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CueBar",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "CueBar",
            path: "Sources/CueBar",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuartzCore"),
            ]
        ),
    ]
)
