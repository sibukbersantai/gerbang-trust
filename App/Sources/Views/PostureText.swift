import GerbangTrustCore

enum PostureText {
    static func name(_ level: TrustLevel) -> String {
        switch level {
        case .trusted: return String(localized: "trusted")
        case .limited: return String(localized: "limited")
        case .untrusted: return String(localized: "not trusted")
        }
    }

    static func title(_ f: PostureFinding) -> String {
        switch f {
        case .jailbreakSuspected: return String(localized: "This device may be jailbroken")
        case .noPasscode: return String(localized: "No passcode is set")
        case .osOutdated(let current, let minimum):
            return String(localized: "iOS is out of date (\(current.description))")
        case .noSecureEnclave: return String(localized: "No built-in security chip")
        case .screenCaptured: return String(localized: "The screen is being recorded or shared")
        case .staleSignals: return String(localized: "Security check is out of date")
        case .noBiometry: return String(localized: "Face ID or Touch ID is off")
        case .appAttestUnavailable: return String(localized: "App integrity check isn't available")
        }
    }

    /// One plain sentence the user can act on, instead of a bare "access denied".
    static func fix(for f: PostureFinding) -> String? {
        switch f {
        case .noPasscode: return String(localized: "Go to Settings > Face ID & Passcode and turn on a passcode.")
        case .osOutdated(_, let minimum):
            return String(localized: "Update to iOS \(minimum.description) or later in Settings > General > Software Update.")
        case .screenCaptured: return String(localized: "Stop screen recording, mirroring or AirPlay.")
        case .staleSignals: return String(localized: "Pull down on the home screen to check again.")
        case .noBiometry: return String(localized: "Turn it on in Settings for faster, safer sign-ins.")
        case .jailbreakSuspected: return String(localized: "Contact your IT team. Work sites stay closed on this device.")
        case .noSecureEnclave: return nil
        case .appAttestUnavailable:
            #if targetEnvironment(simulator)
            return String(localized: "Expected on the Simulator. No action needed.")
            #else
            return String(localized: "Update iOS to the latest version.")
            #endif
        }
    }
}
