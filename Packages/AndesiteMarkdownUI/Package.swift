// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AndesiteMarkdownUI",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
    ],
    products: [
        .library(name: "AndesiteMarkdownUI", targets: ["AndesiteMarkdownUI"]),
    ],
    dependencies: [
        .package(path: "../MarkdownEngine"),
    ],
    targets: [
        .target(
            name: "AndesiteMarkdownUI",
            dependencies: [
                .product(name: "MarkdownEngine", package: "MarkdownEngine"),
                .product(name: "MarkdownEngineCodeBlocks", package: "MarkdownEngine"),
                .product(name: "MarkdownEngineLatex", package: "MarkdownEngine"),
            ],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "AndesiteMarkdownUITests",
            dependencies: ["AndesiteMarkdownUI"]
        ),
    ]
)
