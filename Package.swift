// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClipKnot",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ClipKnotCore", targets: ["ClipKnotCore"]),
        .executable(name: "ClipKnot", targets: ["ClipKnot"]),
        .executable(name: "clipknot-eval", targets: ["ClipKnotEval"]),
        .executable(name: "pasteboard-probe", targets: ["PasteboardProbe"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sqlcipher/SQLCipher.swift", exact: "4.19.0")
    ],
    targets: [
        .target(
            name: "ClipKnotCore",
            dependencies: [.product(name: "SQLCipher", package: "SQLCipher.swift")]),
        .target(name: "ClipKnotUI", dependencies: ["ClipKnotCore"]),
        .executableTarget(name: "ClipKnot", dependencies: ["ClipKnotCore", "ClipKnotUI"]),
        .executableTarget(name: "ClipKnotEval", dependencies: ["ClipKnotCore"]),
        .executableTarget(name: "PasteboardProbe"),
        .testTarget(name: "ClipKnotCoreTests", dependencies: ["ClipKnotCore"]),
        .testTarget(name: "ClipKnotUITests", dependencies: ["ClipKnotUI", "ClipKnotCore"]),
    ]
)
