// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Vigia",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Vigia",
            path: "Sources/Vigia"
        )
    ]
)
