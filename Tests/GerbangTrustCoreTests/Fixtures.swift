import Foundation
@testable import GerbangTrustCore

let t0 = Date(timeIntervalSince1970: 1_800_000_000)

func goodSignals(at date: Date = t0) -> PostureSignals {
    PostureSignals(osVersion: OSVersion(18, 2), hasPasscode: true, biometryEnrolled: true,
                   secureEnclaveAvailable: true, appAttestSupported: true, collectedAt: date)
}

let baseline = PostureBaseline(minimumOS: OSVersion(17, 6))

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Test signer: the "signature" is the message reversed, so tests can check what was signed.
struct ReversingSigner: ApprovalSigner {
    func sign(_ message: Data) throws -> Data { Data(message.reversed()) }
    var publicKey: Data { Data([0x04]) }
}

/// Small deterministic hash for tests (FNV-1a 64, 8 bytes). Not for production use.
let fnv: AuditLog.HashFunction = { data in
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in data { h ^= UInt64(byte); h = h &* 0x100_0000_01b3 }
    return withUnsafeBytes(of: h.bigEndian) { Data($0) }
}

func rule(_ pattern: String, _ min: TrustLevel, auth: TimeInterval? = nil, _ content: ContentPolicy = .strict) -> AccessRule {
    AccessRule(pattern: DomainPattern(pattern)!, minimumTrust: min, maxAuthAge: auth, content: content)
}
