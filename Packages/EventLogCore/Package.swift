// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "EventLogCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "EventLogCore", targets: ["EventLogCore"]),
    ],
    targets: [
        .target(name: "EventLogCore"),
        .testTarget(name: "EventLogCoreTests", dependencies: ["EventLogCore"], resources: [.copy("Fixtures")]),
    ]
)
