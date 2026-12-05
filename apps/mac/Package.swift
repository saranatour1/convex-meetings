// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "MeetingsMac",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "Meetings", targets: ["Meetings"])
  ],
  dependencies: [
    .package(url: "https://github.com/convex/convex-swift.git", exact: "0.9.0")
  ],
  targets: [
    .target(
      name: "MeetingsCore",
      dependencies: [.product(name: "ConvexMobile", package: "convex-swift")]
    ),
    .executableTarget(
      name: "Meetings",
      dependencies: ["MeetingsCore", .product(name: "ConvexMobile", package: "convex-swift")]
    ),
    .testTarget(
      name: "MeetingsCoreTests",
      dependencies: ["MeetingsCore"]
    ),
  ],
  swiftLanguageModes: [.v5]
)
