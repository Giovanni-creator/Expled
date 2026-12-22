// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Expled",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Expled", targets: ["Expled"])
    ],
    targets: [
        .executableTarget(
            name: "Expled",
            path: "Sources/Expled",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("SceneKit"),
                .linkedFramework("PDFKit"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        )
    ]
)
