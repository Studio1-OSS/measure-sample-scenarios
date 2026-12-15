// swift-tools-version: 5.9
// Payment logic with no UIKit or Measure dependency, so it builds and tests
// with `swift test` on macOS or Linux.
import PackageDescription

let package = Package(
    name: "SettleKit",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "SettleKit", targets: ["SettleKit"])],
    targets: [
        .target(name: "SettleKit"),
        .testTarget(name: "SettleKitTests", dependencies: ["SettleKit"]),
    ]
)
