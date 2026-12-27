// swift-tools-version: 6.2
import PackageDescription

var targets: [Target] = [
    .target(name: "Noyau"),
    .testTarget(name: "NoyauTests", dependencies: ["Noyau"]),
]
// Le reste a besoin de macOS : sous Linux, seul le noyau est compilé et testé.
#if os(macOS)
targets += [
    .target(name: "Connexions", dependencies: ["Noyau"]),
    .testTarget(name: "ConnexionsTests", dependencies: ["Connexions", "Noyau"]),
    .executableTarget(name: "DynamicNotifications", dependencies: ["Connexions", "Noyau"]),
    .executableTarget(name: "Prototype", dependencies: ["Connexions", "Noyau"]),
]
#endif

let package = Package(
    name: "DynamicNotifications",
    platforms: [.macOS(.v26)],
    targets: targets,
    swiftLanguageModes: [.v5]
)
