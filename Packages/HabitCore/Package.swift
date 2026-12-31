// swift-tools-version:5.9
// Pure Swift logic shared by the app, its widgets and (later) the Watch app.
// Foundation only, so the tests run on a cheap Linux runner as well as a Mac.
import PackageDescription

// CryptoKit comes with Apple's systems. On Linux, where only the tests run, Apple's swift-crypto
// (Apache 2.0) stands in for it, so nothing is added to the app.
#if os(Linux)
let crypto: [Package.Dependency] = [.package(url: "https://github.com/apple/swift-crypto.git", from: "4.0.0")]
let cryptoTarget: [Target.Dependency] = [.product(name: "Crypto", package: "swift-crypto")]
#else
let crypto: [Package.Dependency] = []
let cryptoTarget: [Target.Dependency] = []
#endif

let package = Package(
    name: "HabitCore",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [
        .library(name: "HabitCore", targets: ["HabitCore"]),
    ],
    dependencies: crypto,
    targets: [
        .target(name: "HabitCore", dependencies: cryptoTarget),
        .testTarget(name: "HabitCoreTests", dependencies: ["HabitCore"]),
    ]
)
