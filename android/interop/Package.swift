// swift-tools-version: 5.9
import PackageDescription

// Makes the files both apps' tests compare against, with the iPhone app's own code, and
// checks files the Android app wrote. See android/README.md.
let package = Package(
    name: "interop",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../Packages/HabitCore")],
    targets: [// SyncScenario.swift is the one HabitCore's own tests use.
              .executableTarget(name: "interop", dependencies: ["HabitCore"])]
)
