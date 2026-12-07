// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Breeze",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "CSMC",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .executableTarget(name: "BreezeHelper", dependencies: ["CSMC"]),
        .executableTarget(name: "Breeze", dependencies: ["CSMC"]),
    ]
)
