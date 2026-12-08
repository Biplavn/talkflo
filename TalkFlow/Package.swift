// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TalkFlow",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "TalkFlow", targets: ["TalkFlow"]),
    ],
    dependencies: [
        // Pinned to a known-good version. Bump intentionally + retest, since
        // WhisperKit major-version changes have moved the DecodingOptions API.
        .package(url: "https://github.com/argmaxinc/WhisperKit", exact: "0.14.1")
    ],
    targets: [
        .executableTarget(
            name: "TalkFlow",
            dependencies: [
                .product(name: "WhisperKit", package: "WhisperKit")
            ],
            path: "Sources/TalkFlow",
            exclude: ["Resources"],
            swiftSettings: [
                .unsafeFlags(["-parse-as-library"])
            ]
        ),
        .testTarget(
            name: "TalkFlowTests",
            dependencies: ["TalkFlow"],
            path: "Tests"
        ),
    ]
)
