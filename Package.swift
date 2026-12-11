// swift-tools-version:5.9
// The Mac side of Crowd Camera: the shared logic as a library, a lab CLI that
// runs it over real recordings and photos, and the tests. The iPhone app
// (CrowdCamera.xcodeproj) compiles the same Sources/CrowdCore files.
import PackageDescription

let package = Package(
    name: "CrowdCamera",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "CrowdCore", targets: ["CrowdCore"])],
    targets: [
        .target(name: "CrowdCore"),
        .executableTarget(name: "crowdlab", dependencies: ["CrowdCore"]),
        .testTarget(name: "CrowdCoreTests", dependencies: ["CrowdCore"], exclude: ["heckle-1128.csv", "walkon-0611.csv"]),
    ]
)
