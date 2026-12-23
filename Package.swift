// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Knob",
    platforms: [.macOS(.v14)],
    targets: [
        // Declarations for Apple's private IOAVService API (DDC/CI over I2C on Apple Silicon).
        .target(
            name: "CIOAV",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .executableTarget(
            name: "Knob",
            dependencies: ["CIOAV"],
            linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("ServiceManagement")]
        ),
    ]
)
