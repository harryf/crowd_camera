// swift-tools-version:5.9
// The Mac side of Comedy Cam: the shared logic as a library, a lab CLI that
// runs it over real recordings and photos, and the tests. The iPhone app
// (ComedyCam.xcodeproj) compiles the same Sources/CamCore files.
import PackageDescription

let package = Package(
    name: "ComedyCam",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "CamCore", targets: ["CamCore"])],
    targets: [
        .target(name: "CamCore"),
        .executableTarget(name: "camlab", dependencies: ["CamCore"]),
        .testTarget(name: "CamCoreTests", dependencies: ["CamCore"], exclude: ["heckle-1128.csv", "walkon-0611.csv"]),
    ]
)
