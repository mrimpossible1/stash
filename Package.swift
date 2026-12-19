// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Stash",
    platforms: [.macOS("15.4")],
    products: [
        .library(name: "StashCore", targets: ["StashCore"]),
        .executable(name: "Stash", targets: ["Stash"]),
        .executable(name: "stash-selftest", targets: ["stash-selftest"]),
    ],
    targets: [
        .target(name: "StashCore", linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("Security")]),
        .executableTarget(
            name: "Stash",
            dependencies: ["StashCore"],
            linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("ServiceManagement")]
        ),
        .executableTarget(name: "stash-selftest", dependencies: ["StashCore"]),
    ]
)
