// swift-tools-version:6.2

import PackageDescription

let package = Package(
    name: "safari-reading-list",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "safari-reading-list", targets: ["safari-reading-list"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0")
    ],
    targets: [
        .executableTarget(
            name: "safari-reading-list",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ]
        ),
        .testTarget(
            name: "safari-reading-list-tests",
            dependencies: ["safari-reading-list"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
