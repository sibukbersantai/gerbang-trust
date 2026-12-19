import CryptoKit
import DeviceCheck
import Foundation
import GerbangTrustCore
import LocalAuthentication
import UIKit

/// Reads posture signals from the device. Every check here is something an app can
/// legitimately see without MDM; it complements (not replaces) an MDM-installed device certificate.
enum PostureCollector {
    @MainActor
    static func collect(now: Date = Date()) -> PostureSignals {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let context = LAContext()
        let hasPasscode = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        let biometry = LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)

        return PostureSignals(
            osVersion: OSVersion(v.majorVersion, v.minorVersion, v.patchVersion),
            hasPasscode: hasPasscode,
            biometryEnrolled: biometry,
            secureEnclaveAvailable: SecureEnclave.isAvailable,
            appAttestSupported: DCAppAttestService.shared.isSupported,
            jailbreakIndicators: jailbreakIndicators(),
            isScreenCaptured: isCaptured(),
            collectedAt: now
        )
    }

    @MainActor
    static func isCaptured() -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.contains { $0.traitCollection.sceneCaptureState == .active }
    }

    /// Heuristics only: a determined attacker can hide these. Real deployments should
    /// add App Attest assertions verified server-side (see README, "Next steps").
    static func jailbreakIndicators() -> [String] {
        #if targetEnvironment(simulator)
        return []
        #else
        var found: [String] = []
        let paths = [
            "/Applications/Cydia.app", "/Applications/Sileo.app", "/var/jb",
            "/private/var/lib/apt", "/usr/sbin/sshd", "/bin/bash", "/etc/apt"
        ]
        for path in paths where FileManager.default.fileExists(atPath: path) {
            found.append(path)
        }
        // A sandboxed app must not be able to write outside its container.
        let probe = "/private/gerbang-probe-\(UUID().uuidString)"
        if (try? "x".write(toFile: probe, atomically: true, encoding: .utf8)) != nil {
            found.append("sandbox-write")
            try? FileManager.default.removeItem(atPath: probe)
        }
        return found
        #endif
    }
}
