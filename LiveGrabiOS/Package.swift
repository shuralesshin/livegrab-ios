// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LiveGrab",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "LiveGrabCore", targets: ["LiveGrab"])
    ],
    targets: [
        .target(
            name: "LiveGrab",
            path: "LiveGrab/Core",
            exclude: []
        ),
        .testTarget(
            name: "LiveGrabCoreTests",
            dependencies: ["LiveGrab"],
            path: "Tests/LiveGrabCoreTests"
        )
    ]
)
