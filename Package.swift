// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YCapture",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "YCapture", resources: [.copy("Languages")])]
)
