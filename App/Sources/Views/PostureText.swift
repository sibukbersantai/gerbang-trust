import GerbangTrustCore

enum PostureText {
    static func name(_ level: TrustLevel) -> String {
        switch level {
        case .trusted: return String(localized: "trusted")
        case .limited: return String(localized: "limited")
        case .untrusted: return String(localized: "untrusted")
        }
    }

    static func title(_ f: PostureFinding) -> String {
        switch f {
        case .jailbreakSuspected: return String(localized: "Device may be jailbroken")
        case .noPasscode: return String(localized: "No passcode set")
        case .osOutdated(let current, let minimum):
            return String(localized: "iOS \(current.description) is older than \(minimum.description)")
        case .noSecureEnclave: return String(localized: "No Secure Enclave")
        case .screenCaptured: return String(localized: "Screen is being recorded or mirrored")
        case .staleSignals: return String(localized: "Device check is out of date")
        case .noBiometry: return String(localized: "Face ID / Touch ID not set up")
        case .appAttestUnavailable: return String(localized: "App Attest unavailable")
        }
    }

    /// One plain sentence the user can act on, instead of a bare "access denied".
    static func fix(for f: PostureFinding) -> String? {
        switch f {
        case .noPasscode: return String(localized: "Set a passcode in Settings > Face ID & Passcode.")
        case .osOutdated(_, let minimum):
            return String(localized: "Update to iOS \(minimum.description) or later in Settings > General > Software Update.")
        case .screenCaptured: return String(localized: "Stop screen recording or mirroring.")
        case .staleSignals: return String(localized: "Pull down to re-check this device.")
        case .noBiometry: return String(localized: "Set up Face ID or Touch ID.")
        case .jailbreakSuspected: return String(localized: "Contact your IT team.")
        case .noSecureEnclave: return nil
        case .appAttestUnavailable: return String(localized: "Normal on the Simulator. On a real iPhone, update iOS.")
        }
    }
}
