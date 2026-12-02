// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Finbar",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "finbar", targets: ["Finbar"]),
    ],
    targets: [
        // Pure logic: states, events, config, packs, HTTP parsing, hook installer.
        // No AppKit here, so everything in it can be unit-tested.
        .target(name: "FinbarCore", path: "Sources/FinbarCore"),
        // The app itself: AppKit, the Touch Bar stage and the command-line interface.
        .executableTarget(
            name: "Finbar",
            dependencies: ["FinbarCore"],
            path: "Sources/Finbar"
        ),
        .testTarget(
            name: "FinbarCoreTests",
            dependencies: ["FinbarCore"],
            path: "Tests/FinbarCoreTests"
        ),
    ]
)
