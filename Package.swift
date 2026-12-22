// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "UltraFinder",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "UltraFinder", targets: ["UltraFinder"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        .executableTarget(
            name: "UltraFinder",
            dependencies: ["Sparkle"],
            path: "Sources/UltraFinder",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("PDFKit"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("ImageIO")
            ]
        )
    ]
)
