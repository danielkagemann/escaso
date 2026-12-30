// swift-tools-version: 5.9
// Nur für die Tests (./test.sh). Die App selbst baut build.sh.

import PackageDescription

let package = Package(
    name: "Escaso",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Escaso", path: "Sources"),
        .testTarget(name: "EscasoTests", dependencies: ["Escaso"], path: "Tests"),
    ]
)
