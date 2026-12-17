// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "UltraFinder",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "UltraFinder", targets: ["UltraFinder"])
    ],
    targets: [
        .executableTarget(
            name: "UltraFinder",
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
