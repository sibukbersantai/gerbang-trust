import CryptoKit
import Foundation
import GerbangTrustCore
import LocalAuthentication

/// Device-bound approval key. The private key is created inside the Secure Enclave,
/// can't be exported or backed up, and each signature needs Face ID / Touch ID
/// with the biometrics enrolled at creation time (`.biometryCurrentSet`), so adding a
/// new fingerprint invalidates it.
///
/// Compared with an OTP seed (a shared secret that a backup or a bad import can leak),
/// a stolen backup of this phone can never approve a sign-in.
final class SecureEnclaveSigner: ApprovalSigner, @unchecked Sendable {
    private static let account = "approval-key"
    private let key: SecureEnclave.P256.Signing.PrivateKey

    /// Loads the key, or creates it on first launch.
    init(context: LAContext? = nil) throws {
        if let blob = Keychain.load(account: Self.account) {
            key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob, authenticationContext: context)
            return
        }
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            [.privateKeyUsage, .biometryCurrentSet],
            &error
        ) else {
            throw error!.takeRetainedValue() as Error
        }
        key = try SecureEnclave.P256.Signing.PrivateKey(accessControl: access, authenticationContext: context)
        // dataRepresentation is an encrypted handle that only this Secure Enclave can use.
        try Keychain.save(key.dataRepresentation, account: Self.account)
    }

    static var isAvailable: Bool { SecureEnclave.isAvailable }

    /// Removes the key handle. Called by the kill switch when an ID is locked or the device revoked.
    static func destroy() { Keychain.delete(account: account) }

    func sign(_ message: Data) throws -> Data {
        // Triggers the Face ID prompt because of the access control set above.
        try key.signature(for: message).derRepresentation
    }

    var publicKey: Data { key.publicKey.x963Representation }
}

/// Used on the Simulator, which has no Secure Enclave. Marked clearly in the UI.
final class SoftwareSigner: ApprovalSigner, @unchecked Sendable {
    private let key = P256.Signing.PrivateKey()
    func sign(_ message: Data) throws -> Data { try key.signature(for: message).derRepresentation }
    var publicKey: Data { key.publicKey.x963Representation }
}
