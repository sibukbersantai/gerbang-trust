import GerbangTrustCore
import LocalAuthentication

/// Shared wording, so the same thing is called the same name on every screen.
/// Glossary: docs/COPY_GUIDE.md.
enum Copy {
    /// "Face ID", "Touch ID", "Optic ID" or "passcode", for buttons like "Confirm with Face ID".
    static var unlockMethod: String {
        let context = LAContext()
        // biometryType reports the hardware even when nothing is enrolled; only name it if it can be used.
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            return String(localized: "passcode")
        }
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return String(localized: "passcode")
        }
    }

    /// One line under "This device is trusted" saying what that means for the user.
    static func meaning(of level: TrustLevel) -> String {
        switch level {
        case .trusted: return String(localized: "All work sites can open.")
        case .limited: return String(localized: "Some work sites are view-only or closed until you fix the items below.")
        case .untrusted: return String(localized: "Work sites are closed until you fix the items below.")
        }
    }

    static func requirement(_ level: TrustLevel) -> String {
        switch level {
        case .trusted: return String(localized: "This site only opens on trusted devices.")
        case .limited: return String(localized: "This site doesn't open on devices that aren't trusted.")
        case .untrusted: return String(localized: "This site opens on any device.")
        }
    }

    static func result(_ outcome: ApprovalOutcome) -> String {
        switch outcome {
        case .approved: return String(localized: "Approved")
        case .wrongNumber: return String(localized: "Declined: the number didn't match")
        case .expired: return String(localized: "Expired before you answered")
        case .deniedByUser: return String(localized: "Declined by you")
        case .blockedAsFatigueAttack: return String(localized: "Blocked: too many requests")
        }
    }

    static func ended(_ reason: TerminationReason) -> String {
        switch reason {
        case .accountLocked:
            return String(localized: "Your IT team locked your account. Work data on this device was removed.")
        case .deviceRemoved:
            return String(localized: "Your IT team removed this device's access. Work data on it was removed.")
        case .signedOutRemotely:
            return String(localized: "You were signed out from another device or by your IT team.")
        case .needsIdentityCheck:
            return String(localized: "Confirm it's you to keep using this site.")
        case .siteNoLongerAllowed:
            return String(localized: "This site closed because this device no longer meets its security rules.")
        }
    }
}
