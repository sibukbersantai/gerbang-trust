import Foundation

/// What a device needs to join an organisation. It arrives as a QR code, an enrolment
/// link (`gerbang://enroll?...`) or an 8-character code typed by hand, so a phone can be
/// set up without a PC and without a camera.
public struct EnrollmentPayload: Equatable, Sendable {
    public static let currentVersion = 1

    public let organisation: String
    public let code: String
    public let expiresAt: Date?

    public init(organisation: String, code: String, expiresAt: Date?) {
        self.organisation = organisation
        self.code = code
        self.expiresAt = expiresAt
    }
}

/// Every way a scan or typed code can be wrong, each with words a user can act on.
/// The incumbent shows strings such as "authseed not found" or "version x is expected"
/// for these cases (see docs/research/TEARDOWN.md).
public enum EnrollmentError: Error, Equatable, Sendable {
    case empty
    case isOneTimePasswordQR
    case isOrdinaryWebLink(host: String)
    case unsupportedVersion(Int)
    case missingField(String)
    case badCode
    case expired(Date)
    case unrecognised
    /// The server says this code was already used to set up a device.
    case alreadyUsed
    /// The server says this person's account is locked.
    case accountLocked
    /// The phone couldn't reach the organisation's server, or got an answer it didn't understand.
    case cantReachServer(host: String)

    public var title: String {
        switch self {
        case .empty: return "No setup code entered"
        case .isOneTimePasswordQR: return "That's a sign-in code QR, not a setup QR"
        case .isOrdinaryWebLink: return "That's a website link, not a setup QR"
        case .unsupportedVersion: return "This app needs an update"
        case .missingField, .unrecognised: return "That isn't a Gerbang Trust setup code"
        case .badCode: return "Check the setup code"
        case .expired: return "This setup code has expired"
        case .alreadyUsed: return "This setup code was already used"
        case .accountLocked: return "Your account is locked"
        case .cantReachServer: return "Can't reach your organisation"
        }
    }

    /// English wording for logs and tests; the app shows the localized version (OnboardingText).
    public var remedy: String {
        switch self {
        case .empty, .unrecognised, .missingField:
            return "Use the setup QR code or setup code your IT team sent you."
        case .isOneTimePasswordQR:
            return "Sign-in code QRs go in an authenticator app. To set up this device, use the setup QR code your IT team sent you."
        case .isOrdinaryWebLink(let host):
            return "This QR opens \(host). Ask your IT team for a setup QR code."
        case .unsupportedVersion:
            return "Update Gerbang Trust in the App Store, then scan the code again."
        case .badCode:
            return "Setup codes have 8 letters and numbers, like K7QD-2M9X."
        case .expired, .alreadyUsed:
            return "Ask your IT team for a new setup code."
        case .accountLocked:
            return "Contact your IT team to unlock your account, then try again."
        case .cantReachServer(let host):
            return "Check your internet connection and try again. If it keeps failing, tell your IT team that \(host) isn't answering."
        }
    }
}

public enum EnrollmentParser {
    /// Crockford-style alphabet: no I, L, O, U, so codes survive being read aloud.
    static let alphabet = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// Normalises a typed code: case-insensitive, ignores spaces and dashes, maps O→0 and I/L→1.
    public static func normaliseCode(_ raw: String) -> String? {
        var out = ""
        for ch in raw.uppercased() {
            switch ch {
            case " ", "-": continue
            case "O": out.append("0")
            case "I", "L": out.append("1")
            default:
                guard alphabet.contains(ch) else { return nil }
                out.append(ch)
            }
        }
        return out.count == 8 ? out : nil
    }

    /// Parses a QR string, an enrolment link or a typed code.
    /// A typed code alone needs the organisation, which comes from the default config.
    public static func parse(_ raw: String, defaultOrganisation: String?, now: Date) -> Result<EnrollmentPayload, EnrollmentError> {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failure(.empty) }

        let lower = text.lowercased()
        if lower.hasPrefix("otpauth://") || lower.hasPrefix("otpauth-migration://") {
            return .failure(.isOneTimePasswordQR)
        }

        if let url = URL(string: text), let scheme = url.scheme?.lowercased() {
            if scheme == "gerbang" { return parseLink(url, now: now) }
            if scheme == "https" || scheme == "http" {
                // Universal-link form: https://<org>/.well-known/gerbang/enroll?...
                if url.path.hasPrefix("/.well-known/gerbang/enroll"), let host = url.host {
                    return parseLink(url, overrideOrganisation: host, now: now)
                }
                return .failure(.isOrdinaryWebLink(host: url.host ?? text))
            }
        }

        if let code = normaliseCode(text) {
            guard let org = defaultOrganisation else { return .failure(.missingField("org")) }
            return .success(EnrollmentPayload(organisation: org, code: code, expiresAt: nil))
        }
        // Looks like a code attempt (short, alphanumeric) but malformed.
        if text.count <= 12, text.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == " " }) {
            return .failure(.badCode)
        }
        return .failure(.unrecognised)
    }

    private static func parseLink(_ url: URL, overrideOrganisation: String? = nil, now: Date) -> Result<EnrollmentPayload, EnrollmentError> {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        if url.scheme?.lowercased() == "gerbang", url.host != "enroll" { return .failure(.unrecognised) }
        let version = Int(value("v") ?? "") ?? 0
        guard version >= 1 else { return .failure(.missingField("v")) }
        guard version <= EnrollmentPayload.currentVersion else { return .failure(.unsupportedVersion(version)) }
        guard let org = overrideOrganisation ?? value("org"), !org.isEmpty else { return .failure(.missingField("org")) }
        guard let rawCode = value("code") else { return .failure(.missingField("code")) }
        guard let code = normaliseCode(rawCode) else { return .failure(.badCode) }

        var expiry: Date?
        if let exp = value("exp") {
            guard let seconds = TimeInterval(exp) else { return .failure(.missingField("exp")) }
            let date = Date(timeIntervalSince1970: seconds)
            if date <= now { return .failure(.expired(date)) }
            expiry = date
        }
        return .success(EnrollmentPayload(organisation: org.lowercased(), code: code, expiresAt: expiry))
    }
}

/// Where this device stands with its organisation.
public enum EnrollmentState: Equatable, Sendable, Codable {
    case notEnrolled
    case pendingApproval(organisation: String, requestedAt: Date)
    case enrolled(organisation: String, deviceID: String, expiresAt: Date)
    case denied(organisation: String)

    /// True when the enrolment ends within `warnWindow`, so the app can offer renewal early
    /// instead of failing with "security code has expired".
    public func needsRenewal(now: Date, warnWindow: TimeInterval = 7 * 24 * 3600) -> Bool {
        guard case .enrolled(_, _, let expiresAt) = self else { return false }
        return expiresAt.timeIntervalSince(now) <= warnWindow
    }

    public func isActive(now: Date) -> Bool {
        guard case .enrolled(_, _, let expiresAt) = self else { return false }
        return expiresAt > now
    }
}
