// swift-tools-version:5.9
// Pure Swift logic shared by the app, its widgets and (later) the Watch app.
// Foundation only, so the tests run on a cheap Linux runner as well as a Mac.
import PackageDescription

let package = Package(
    name: "HabitCore",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [
        .library(name: "HabitCore", targets: ["HabitCore"]),
    ],
    targets: [
        .target(name: "HabitCore"),
        .testTarget(name: "HabitCoreTests", dependencies: ["HabitCore"]),
    ]
)
