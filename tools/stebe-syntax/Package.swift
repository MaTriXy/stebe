// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "stebe-syntax",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "stebe-syntax", targets: ["stebe-syntax"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "603.0.2"),
    ],
    targets: [
        .executableTarget(
            name: "stebe-syntax",
            dependencies: [
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
            ]
        ),
    ]
)
