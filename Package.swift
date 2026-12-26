// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CGScanKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "CGScanKit",
            targets: ["CGScanKit"]
        )
    ],
    targets: [
        .binaryTarget(
            name: "CGScanCore",
            path: "Sources/Core/CGScanCore.xcframework"
        ),
        .target(
            name: "CGScanKit",
            dependencies: ["CGScanCore"],
            path: "Sources",
            exclude: ["Public/CGScanKit.h", "Core"],
            resources: [
                .process("Resources/en.lproj"),
                .process("Resources/zh-Hans.lproj"),
                .process("Resources/ja.lproj"),
                .copy("Resources/PrivacyInfo.xcprivacy")
            ],
            linkerSettings: [
                .linkedLibrary("c++"),
                .linkedLibrary("iconv"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Accelerate"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreMotion"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("PhotosUI"),
                .linkedFramework("UIKit"),
                .linkedFramework("Vision")
            ]
        ),
        .testTarget(
            name: "CGScanKitTests",
            dependencies: ["CGScanKit", "CGScanCore"],
            path: "Tests/CGScanKitTests"
        )
    ]
)
