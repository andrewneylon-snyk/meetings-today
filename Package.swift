// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MeetingsToday",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "MeetingsToday", path: "Sources/MeetingsToday")
    ]
)
