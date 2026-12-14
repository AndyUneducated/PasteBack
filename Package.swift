// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PasteBack",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "PasteBackCore", targets: ["PasteBackCore"]),
        .executable(name: "PasteBack", targets: ["PasteBack"]),
    ],
    targets: [
        .target(name: "PasteBackCore"),
        .executableTarget(name: "PasteBack", dependencies: ["PasteBackCore"]),
        .testTarget(name: "PasteBackCoreTests", dependencies: ["PasteBackCore"]),
    ],
    swiftLanguageModes: [.v5]
)
