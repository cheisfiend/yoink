// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Yoink",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Yoink", targets: ["Yoink"])
    ],
    targets: [
        .executableTarget(
            name: "Yoink",
            path: "Sources/Yoink",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
