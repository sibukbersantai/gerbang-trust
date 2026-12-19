// swift-tools-version:5.9
import PackageDescription

// One package, two halves that share code:
// - GerbangTrustCore: pure Swift + Foundation. Policy engine, posture scoring, setup codes,
//   approval signing format and the JSON wire protocol. The iOS app and the server both use it,
//   and it is unit-tested on macOS, iOS and Linux.
// - GerbangServer + gerbang-server: the self-hosted server (Hummingbird 2, swift-crypto).
// Everything that needs Apple frameworks (CryptoKit, LocalAuthentication, WebKit) lives in App/.
let package = Package(
    name: "GerbangTrust",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GerbangTrustCore", targets: ["GerbangTrustCore"]),
        .library(name: "GerbangServer", targets: ["GerbangServer"]),
        .executable(name: "gerbang-server", targets: ["gerbang-server"])
    ],
    dependencies: [
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.65.0")
    ],
    targets: [
        .target(name: "GerbangTrustCore"),
        .testTarget(name: "GerbangTrustCoreTests", dependencies: ["GerbangTrustCore"]),

        .target(
            name: "GerbangServer",
            dependencies: [
                "GerbangTrustCore",
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "NIOFoundationCompat", package: "swift-nio")
            ]
        ),
        .executableTarget(
            name: "gerbang-server",
            dependencies: ["GerbangServer", .product(name: "Hummingbird", package: "hummingbird")]
        ),
        .testTarget(
            name: "GerbangServerTests",
            dependencies: [
                "GerbangServer",
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HummingbirdTesting", package: "hummingbird"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "Crypto", package: "swift-crypto")
            ]
        )
    ]
)
