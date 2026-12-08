// swift-tools-version: 5.9
import PackageDescription

// ZMFCore holds every piece of ZMF Navigator logic that does not depend on
// UIKit, MapKit or AVFoundation, so it can be unit-tested with `swift test`.
let package = Package(
    name: "ZMFCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ZMFCore", targets: ["ZMFCore"])
    ],
    targets: [
        .target(name: "ZMFCore"),
        .testTarget(name: "ZMFCoreTests", dependencies: ["ZMFCore"])
    ]
)
