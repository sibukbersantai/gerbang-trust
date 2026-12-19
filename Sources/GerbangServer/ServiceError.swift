import Foundation

/// A refusal with a stable code for programs, plain words for people, and an HTTP status.
public struct ServiceError: Error, Equatable, Sendable {
    public let status: Int
    public let code: String
    public let message: String

    public init(_ status: Int, _ code: String, _ message: String) {
        self.status = status
        self.code = code
        self.message = message
    }

    static let unauthorized = ServiceError(401, "unauthorized", "Sign in with a valid token.")
    static let badRequest = ServiceError(400, "bad_request", "The request body isn't valid JSON for this endpoint.")
    static let setupCodeUnknown = ServiceError(404, "setup_code_unknown", "This setup code doesn't exist. Check it, or ask your IT team for a new one.")
    static let setupCodeUsed = ServiceError(409, "setup_code_used", "This setup code was already used. Ask your IT team for a new one.")
    static let setupCodeExpired = ServiceError(410, "setup_code_expired", "This setup code has expired. Ask your IT team for a new one.")
    static let badPublicKey = ServiceError(400, "bad_public_key", "The device key isn't a P-256 public key in X9.63 form.")
    static let accountLocked = ServiceError(403, "account_locked", "This account is locked. Contact your IT team.")
    static let deviceRevoked = ServiceError(403, "device_revoked", "This device's access was removed.")
    static let deviceExpired = ServiceError(401, "device_expired", "This device's access has ended. Set it up again with a new setup code.")
    static let deviceUnknown = ServiceError(404, "device_unknown", "No device has this ID.")
    static let approvalUnknown = ServiceError(404, "approval_unknown", "No sign-in request has this ID.")
    static let approvalClosed = ServiceError(409, "approval_closed", "This sign-in request was already answered or has expired.")
    static let approvalNotForDevice = ServiceError(403, "approval_not_for_device", "This sign-in request belongs to another person.")
    static let badSignature = ServiceError(401, "bad_signature", "The answer's signature doesn't match this device's key.")
    static let clockSkew = ServiceError(400, "clock_skew", "The answer's time is too far from the server's time. Check the phone's date and time.")
    static let noDevice = ServiceError(409, "no_device", "This person has no active device to approve sign-ins.")
    static func invalid(_ field: String, _ why: String) -> ServiceError {
        ServiceError(422, "invalid_\(field)", why)
    }
}
