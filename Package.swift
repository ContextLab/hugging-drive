// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HuggingDrive",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "HuggingDriveCore", targets: ["HuggingDriveCore"]),
        .executable(name: "HuggingDrive", targets: ["HuggingDrive"]),
    ],
    targets: [
        .target(name: "HuggingDriveCore"),
        .executableTarget(name: "HuggingDrive", dependencies: ["HuggingDriveCore"]),
        .testTarget(name: "HuggingDriveCoreTests", dependencies: ["HuggingDriveCore"]),
        .testTarget(name: "HuggingDriveAppTests", dependencies: ["HuggingDrive", "HuggingDriveCore"]),
    ]
)
