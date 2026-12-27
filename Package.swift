// swift-tools-version: 6.2
import PackageDescription

// L'app s'ajoutera ici sous « #if os(macOS) » : sous Linux, seul le noyau est compilé et testé.
let package = Package(
    name: "DynamicsNotifications",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "Noyau"),
        .testTarget(name: "NoyauTests", dependencies: ["Noyau"]),
    ],
    swiftLanguageModes: [.v5]
)
