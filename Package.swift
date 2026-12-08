// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Kista",
  platforms: [.macOS("27.0")],
  targets: [
    .target(name: "KistaCore"),
    .executableTarget(name: "kista", dependencies: ["KistaCore"]), // CLI: Foundation only, so it starts fast on every prompt
    .executableTarget(name: "KistaApp", dependencies: ["KistaCore"]),
    .testTarget(name: "KistaCoreTests", dependencies: ["KistaCore"]),
  ],
  swiftLanguageModes: [.v5]
)
