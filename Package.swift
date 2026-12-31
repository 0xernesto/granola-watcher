// swift-tools-version: 6.0
/// Builds the Granola Watcher menu bar executable.
import PackageDescription

let package = Package(
    name: "granola-watcher",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "GranolaWatcher")]
)
