// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScanDrop",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "ScanDrop", targets: ["ScanDrop"]),
    ],
    targets: [
        .target(name: "ScanCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "ScanDrop", dependencies: ["ScanCore"]),
    ]
)
