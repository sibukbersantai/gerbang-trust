// swift-tools-version:5.9
import PackageDescription

// GerbangTrustCore is pure Swift + Foundation so it can be unit-tested on
// macOS, iOS and Linux. Everything that needs Apple frameworks (CryptoKit,
// LocalAuthentication, WebKit, DeviceCheck) lives in the iOS app target under App/.
let package = Package(
    name: "GerbangTrust",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GerbangTrustCore", targets: ["GerbangTrustCore"])
    ],
    targets: [
        .target(name: "GerbangTrustCore"),
        .testTarget(name: "GerbangTrustCoreTests", dependencies: ["GerbangTrustCore"])
    ]
)
