// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "sleepless",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "sleepless", targets: ["sleepless"]),
        .executable(name: "SleeplessApp", targets: ["SleeplessApp"]),
        .library(name: "SleeplessKit", targets: ["SleeplessKit"]),
    ],
    targets: [
        .target(name: "SleeplessKit"),
        .executableTarget(name: "sleepless", dependencies: ["SleeplessKit"]),
        .executableTarget(name: "SleeplessApp", dependencies: ["SleeplessKit"]),
        .testTarget(
            name: "SleeplessKitTests",
            dependencies: ["SleeplessKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
