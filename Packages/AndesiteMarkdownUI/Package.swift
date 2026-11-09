// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AndesiteMarkdownUI",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
        .visionOS(.v1),
    ],
    products: [
        .library(name: "AndesiteMarkdownUI", targets: ["AndesiteMarkdownUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/nodes-app/swift-markdown-engine", exact: "0.12.0"),
    ],
    targets: [
        .target(
            name: "AndesiteMarkdownUI",
            dependencies: [
                .product(name: "MarkdownEngine", package: "swift-markdown-engine",
                         condition: .when(platforms: [.macOS])),
                .product(name: "MarkdownEngineCodeBlocks", package: "swift-markdown-engine",
                         condition: .when(platforms: [.macOS])),
                .product(name: "MarkdownEngineLatex", package: "swift-markdown-engine",
                         condition: .when(platforms: [.macOS])),
            ],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "AndesiteMarkdownUITests",
            dependencies: ["AndesiteMarkdownUI"]
        ),
    ]
)
