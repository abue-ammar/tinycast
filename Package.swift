// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "TinycastWorkspace",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "FileIndexing", targets: ["FileIndexing"]),
        .library(name: "DictationCore", targets: ["DictationCore"]),
        .library(name: "ProcessIO", targets: ["ProcessIO"])
    ],
    dependencies: [
        .package(path: "Packages/CalculatorEngine"),
        .package(path: "Packages/SyntaxHighlighting")
    ],
    targets: [
        .target(name: "FileIndexing"),
        .target(name: "DictationCore"),
        .target(name: "ProcessIO"),
        .executableTarget(
            name: "Tinycast",
            dependencies: [
                "CalculatorEngine", "SyntaxHighlighting", "FileIndexing", "DictationCore", "ProcessIO"
            ],
            path: "Tinycast",
            exclude: [
                "Assets.xcassets", "tinycast.icon", "Info.plist", "Tinycast.entitlements",
                "TinycastCloud.entitlements"
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"), .process("Resources/InfoPlist.xcstrings"),
                .copy("Resources/EmojiKeywords"),
                .copy("Resources/NowPlaying.js"), .copy("Resources/RaycastRuntime.generated.js")
            ]),
        .executableTarget(name: "ClipboardTextHelper", path: "Helpers/ClipboardTextHelper"),
        .executableTarget(
            name: "FileIndexHelper", dependencies: ["FileIndexing"], path: "Helpers/FileIndexHelper"),
        .executableTarget(
            name: "DictationHelper", dependencies: ["DictationCore", "ProcessIO"],
            path: "Helpers/DictationHelper", exclude: ["Info.plist"]),
        .testTarget(
            name: "TinycastTests",
            dependencies: [
                "Tinycast", "CalculatorEngine", "FileIndexing", "DictationCore", "ProcessIO",
                "ClipboardTextHelper", "DictationHelper"
            ],
            resources: [.copy("Fixtures")])
    ]
)
