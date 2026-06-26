// swift-tools-version: 6.0
import PackageDescription

// This machine has Command Line Tools only (no full Xcode): XCTest is absent and the
// Swift Testing framework is present but off the default search/runtime path. The
// framework flags that let it compile, link, and run cannot be expressed as test-target
// settings here (baked-in flags build the bundle but silently run the empty XCTest
// runner instead of the Swift Testing suite — a false pass). They must be passed on the
// `swift test` command line, so run tests via `./scripts/test.sh`, not plain `swift test`.

let package = Package(
    name: "SessionDots",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SessionDotsCore"),
        .executableTarget(
            name: "SessionDots",
            dependencies: ["SessionDotsCore"]
        ),
        .testTarget(
            name: "SessionDotsCoreTests",
            dependencies: ["SessionDotsCore"]
        ),
    ]
)
