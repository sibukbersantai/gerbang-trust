import GerbangTrustCore

enum PostureText {
    static func name(_ level: TrustLevel) -> String {
        switch level {
        case .trusted: return "trusted"
        case .limited: return "limited"
        case .untrusted: return "untrusted"
        }
    }

    static func title(_ f: PostureFinding) -> String {
        switch f {
        case .jailbreakSuspected: return "Device may be jailbroken"
        case .noPasscode: return "No passcode set"
        case .osOutdated(let current, let minimum): return "iOS \(current) is older than \(minimum)"
        case .noSecureEnclave: return "No Secure Enclave"
        case .screenCaptured: return "Screen is being recorded or mirrored"
        case .staleSignals: return "Device check is out of date"
        case .noBiometry: return "Face ID / Touch ID not set up"
        case .appAttestUnavailable: return "App Attest unavailable"
        }
    }

    /// One plain sentence the user can act on, instead of a bare "access denied".
    static func fix(for f: PostureFinding) -> String? {
        switch f {
        case .noPasscode: return "Set a passcode in Settings > Face ID & Passcode."
        case .osOutdated(_, let minimum): return "Update to iOS \(minimum) or later in Settings > General > Software Update."
        case .screenCaptured: return "Stop screen recording or mirroring."
        case .staleSignals: return "Pull down to re-check this device."
        case .noBiometry: return "Set up Face ID or Touch ID."
        case .jailbreakSuspected: return "Contact your IT team."
        case .noSecureEnclave, .appAttestUnavailable: return nil
        }
    }
}
