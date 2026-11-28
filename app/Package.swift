// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "KalletWPLogin",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "KalletLoginCore"),
        .executableTarget(name: "KalletWPLogin", dependencies: ["KalletLoginCore"]),
        .testTarget(name: "KalletLoginCoreTests", dependencies: ["KalletLoginCore"]),
    ]
)
