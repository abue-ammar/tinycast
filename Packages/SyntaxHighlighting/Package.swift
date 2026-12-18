// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "SyntaxHighlighting",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SyntaxHighlighting", targets: ["SyntaxHighlighting"])
    ],
    targets: [
        .target(name: "SyntaxHighlighting"),
        .testTarget(name: "SyntaxHighlightingTests", dependencies: ["SyntaxHighlighting"])
    ]
)
