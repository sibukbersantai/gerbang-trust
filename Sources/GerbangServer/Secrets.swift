import Crypto
import Foundation
import GerbangTrustCore

enum Secrets {
    static func sha256(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

    /// Compares two secrets in time that doesn't depend on where they differ.
    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = sha256(Data(a.utf8)), y = sha256(Data(b.utf8))
        var diff: UInt8 = 0
        for (l, r) in zip(x, y) { diff |= l ^ r }
        return diff == 0
    }

    static func randomBytes(_ count: Int) -> Data {
        var rng = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &rng) })
    }

    /// 256-bit token, base64url without padding.
    static func token() -> String {
        randomBytes(32).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// 8 characters from the setup-code alphabet (no I, L, O, U): 40 bits.
    static func setupCode() -> String {
        let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        var rng = SystemRandomNumberGenerator()
        return String((0..<8).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &rng)] })
    }

    static func isValidPublicKey(_ data: Data) -> Bool {
        (try? P256.Signing.PublicKey(x963Representation: data)) != nil
    }

    static func verify(signature: Data, message: Data, publicKey: Data) -> Bool {
        guard let key = try? P256.Signing.PublicKey(x963Representation: publicKey),
              let sig = try? P256.Signing.ECDSASignature(derRepresentation: signature) else { return false }
        return key.isValidSignature(sig, for: message)
    }

    static let auditHash: AuditLog.HashFunction = { sha256($0) }
}
