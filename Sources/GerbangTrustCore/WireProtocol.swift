import Foundation

/// The JSON contract between the iOS app and a self-hosted Gerbang server.
/// It lives in the core package so the phone and the server compile the same types:
/// a field can't be renamed on one side and forgotten on the other.
///
/// Times are Unix seconds (Int64) and binary values are base64, so any language can speak it.
/// Full reference: docs/API.md.
public enum GerbangAPI {
    public static let version = 1

    // MARK: Enrolment

    /// An admin asks for a single-use setup code for one person.
    public struct SetupCodeRequest: Codable, Equatable, Sendable {
        public var user: String
        public var validForSeconds: Int?
        public init(user: String, validForSeconds: Int? = nil) {
            self.user = user
            self.validForSeconds = validForSeconds
        }
    }

    public struct SetupCodeResponse: Codable, Equatable, Sendable {
        /// Formatted for reading aloud, like K7QD-2M9X.
        public var code: String
        public var expiresAt: Int64
        /// Opens the app straight into setup: gerbang://enroll?...
        public var link: String
        /// Same, as an https link that works when the app isn't installed yet.
        public var universalLink: String
        public init(code: String, expiresAt: Int64, link: String, universalLink: String) {
            self.code = code
            self.expiresAt = expiresAt
            self.link = link
            self.universalLink = universalLink
        }
    }

    public struct EnrollRequest: Codable, Equatable, Sendable {
        public var code: String
        /// P-256 public key, ANSI X9.63 uncompressed, base64. Made in the Secure Enclave on a real phone.
        public var publicKey: String
        public var deviceName: String
        public var platform: String
        public init(code: String, publicKey: String, deviceName: String, platform: String) {
            self.code = code
            self.publicKey = publicKey
            self.deviceName = deviceName
            self.platform = platform
        }
    }

    public struct EnrollResponse: Codable, Equatable, Sendable {
        public var deviceID: String
        /// Bearer token for /v1/device/... calls. The server only keeps its hash.
        public var deviceToken: String
        public var organisation: String
        public var user: String
        public var expiresAt: Int64
        public var policy: PolicyDocument
        public init(deviceID: String, deviceToken: String, organisation: String, user: String,
                    expiresAt: Int64, policy: PolicyDocument) {
            self.deviceID = deviceID
            self.deviceToken = deviceToken
            self.organisation = organisation
            self.user = user
            self.expiresAt = expiresAt
            self.policy = policy
        }
    }

    // MARK: Events (long poll)

    public enum EventType: String, Codable, Sendable, CaseIterable {
        case identityLocked = "identity_locked"
        case identityUnlocked = "identity_unlocked"
        case deviceRevoked = "device_revoked"
        case sessionRevoked = "session_revoked"
        case approvalRequested = "approval_requested"
        case approvalResolved = "approval_resolved"
        case policyChanged = "policy_changed"

        /// The OpenID CAEP / RISC event type with the same meaning, when there is one,
        /// so the events can be bridged to an identity provider's Shared Signals stream.
        public var sharedSignalsType: String? {
            switch self {
            case .identityLocked: return "https://schemas.openid.net/secevent/risc/event-type/account-disabled"
            case .identityUnlocked: return "https://schemas.openid.net/secevent/risc/event-type/account-enabled"
            case .deviceRevoked: return "https://schemas.openid.net/secevent/caep/event-type/device-compliance-change"
            case .sessionRevoked: return "https://schemas.openid.net/secevent/caep/event-type/session-revoked"
            case .approvalRequested, .approvalResolved, .policyChanged: return nil
            }
        }
    }

    /// What the phone sees of a sign-in request. It never contains the right number:
    /// the person has to read it from the sign-in screen, and the server checks the pick.
    public struct ApprovalPush: Codable, Equatable, Sendable {
        public var id: String
        public var application: String
        public var location: String?
        public var createdAt: Int64
        public var lifetimeSeconds: Int
        public var options: [Int]
        public init(id: String, application: String, location: String?, createdAt: Int64,
                    lifetimeSeconds: Int, options: [Int]) {
            self.id = id
            self.application = application
            self.location = location
            self.createdAt = createdAt
            self.lifetimeSeconds = lifetimeSeconds
            self.options = options
        }
    }

    public struct DeviceEvent: Codable, Equatable, Sendable {
        /// Per device, only goes up. The phone ignores anything at or below the last one it saw.
        public var sequence: UInt64
        public var type: EventType
        public var issuedAt: Int64
        public var approval: ApprovalPush?
        public var approvalID: String?
        public init(sequence: UInt64, type: EventType, issuedAt: Int64,
                    approval: ApprovalPush? = nil, approvalID: String? = nil) {
            self.sequence = sequence
            self.type = type
            self.issuedAt = issuedAt
            self.approval = approval
            self.approvalID = approvalID
        }

        /// The kill-switch event for SessionGuard, or nil for events that don't end a session.
        public var revocation: RevocationEvent? {
            let date = Date(timeIntervalSince1970: TimeInterval(issuedAt))
            switch type {
            case .identityLocked: return RevocationEvent(sequence: sequence, kind: .identityLocked, issuedAt: date)
            case .identityUnlocked: return RevocationEvent(sequence: sequence, kind: .identityUnlocked, issuedAt: date)
            case .deviceRevoked: return RevocationEvent(sequence: sequence, kind: .deviceRevoked, issuedAt: date)
            case .sessionRevoked: return RevocationEvent(sequence: sequence, kind: .sessionRevoked, issuedAt: date)
            case .approvalRequested, .approvalResolved, .policyChanged: return nil
            }
        }

        /// The sign-in request in the shape the approval screen uses.
        public var approvalRequest: ApprovalRequest? {
            guard type == .approvalRequested, let push = approval else { return nil }
            return ApprovalRequest(id: push.id, application: push.application,
                                   approximateLocation: push.location,
                                   createdAt: Date(timeIntervalSince1970: TimeInterval(push.createdAt)),
                                   lifetime: TimeInterval(push.lifetimeSeconds),
                                   numberOnSignInScreen: 0, options: push.options)
        }
    }

    public struct EventsResponse: Codable, Equatable, Sendable {
        public var events: [DeviceEvent]
        public init(events: [DeviceEvent]) { self.events = events }
    }

    // MARK: Sign-in approvals

    /// Sent by whatever needs a second factor: an identity provider hook, a VPN, an SSH login.
    public struct ApprovalCreateRequest: Codable, Equatable, Sendable {
        public var user: String
        public var application: String
        public var location: String?
        public init(user: String, application: String, location: String? = nil) {
            self.user = user
            self.application = application
            self.location = location
        }
    }

    public enum ApprovalStatus: String, Codable, Sendable {
        case pending
        case approved
        case denied
        case wrongNumber = "wrong_number"
        case expired
        case blockedTooManyRequests = "blocked_too_many_requests"
        case blockedAccountLocked = "blocked_account_locked"

        public var isFinal: Bool { self != .pending }
    }

    public struct ApprovalCreateResponse: Codable, Equatable, Sendable {
        public var id: String
        public var status: ApprovalStatus
        /// Show this on the sign-in screen. Nil when the request was blocked.
        public var numberToShow: Int?
        public var expiresAt: Int64
        public init(id: String, status: ApprovalStatus, numberToShow: Int?, expiresAt: Int64) {
            self.id = id
            self.status = status
            self.numberToShow = numberToShow
            self.expiresAt = expiresAt
        }
    }

    public struct ApprovalStatusResponse: Codable, Equatable, Sendable {
        public var id: String
        public var status: ApprovalStatus
        public var decidedByDevice: String?
        public init(id: String, status: ApprovalStatus, decidedByDevice: String? = nil) {
            self.id = id
            self.status = status
            self.decidedByDevice = decidedByDevice
        }
    }

    /// The phone's answer, signed with its device key (see SignedApproval for the signed bytes).
    public struct ApprovalAnswer: Codable, Equatable, Sendable {
        /// 0 when the person tapped "No, it wasn't me".
        public var chosenNumber: Int
        /// True means "this is me, and I picked chosenNumber".
        public var approved: Bool
        public var decidedAt: Int64
        /// ECDSA P-256 / SHA-256, DER, base64.
        public var signature: String
        public init(chosenNumber: Int, approved: Bool, decidedAt: Int64, signature: String) {
            self.chosenNumber = chosenNumber
            self.approved = approved
            self.decidedAt = decidedAt
            self.signature = signature
        }

        public init(_ signed: SignedApproval) {
            self.init(chosenNumber: signed.chosenNumber, approved: signed.approved,
                      decidedAt: Int64(signed.decidedAt.timeIntervalSince1970.rounded(.down)),
                      signature: signed.signature.base64EncodedString())
        }

        /// Builds and signs an answer. `chosenNumber` nil means "No, it wasn't me".
        /// The phone doesn't know the right number, so it can't judge the pick: the server does.
        public static func signed(requestID: String, chosenNumber: Int?, at date: Date,
                                  signer: ApprovalSigner) throws -> ApprovalAnswer {
            var answer = ApprovalAnswer(chosenNumber: chosenNumber ?? 0, approved: chosenNumber != nil,
                                        decidedAt: Int64(date.timeIntervalSince1970.rounded(.down)), signature: "")
            answer.signature = try signer.sign(answer.signedMessage(requestID: requestID)).base64EncodedString()
            return answer
        }

        /// The exact bytes the phone signed.
        public func signedMessage(requestID: String) -> Data {
            SignedApproval.message(requestID: requestID, chosenNumber: chosenNumber,
                                   decidedAt: Date(timeIntervalSince1970: TimeInterval(decidedAt)),
                                   approved: approved)
        }
    }

    /// Extends this device's access. Signed with the device key, so a copied token alone can't renew.
    public struct RenewRequest: Codable, Equatable, Sendable {
        public var at: Int64
        public var signature: String
        public init(at: Int64, signature: String) {
            self.at = at
            self.signature = signature
        }

        public static func message(deviceID: String, at: Int64) -> Data {
            Data("v1|renew|\(deviceID)|\(at)".utf8)
        }

        public static func signed(deviceID: String, at date: Date, signer: ApprovalSigner) throws -> RenewRequest {
            let at = Int64(date.timeIntervalSince1970.rounded(.down))
            return RenewRequest(at: at, signature: try signer.sign(message(deviceID: deviceID, at: at)).base64EncodedString())
        }
    }

    public struct RenewResponse: Codable, Equatable, Sendable {
        public var expiresAt: Int64
        public init(expiresAt: Int64) { self.expiresAt = expiresAt }
    }

    // MARK: Admin views

    public struct DeviceSummary: Codable, Equatable, Sendable {
        public var id: String
        public var user: String
        public var name: String
        public var platform: String
        public var enrolledAt: Int64
        public var expiresAt: Int64
        public var lastSeenAt: Int64?
        public var revoked: Bool
        public init(id: String, user: String, name: String, platform: String, enrolledAt: Int64,
                    expiresAt: Int64, lastSeenAt: Int64?, revoked: Bool) {
            self.id = id
            self.user = user
            self.name = name
            self.platform = platform
            self.enrolledAt = enrolledAt
            self.expiresAt = expiresAt
            self.lastSeenAt = lastSeenAt
            self.revoked = revoked
        }
    }

    public struct AuditEntryView: Codable, Equatable, Sendable {
        public var index: Int
        public var at: Int64
        public var event: String
        public var hash: String
        public init(index: Int, at: Int64, event: String, hash: String) {
            self.index = index
            self.at = at
            self.event = event
            self.hash = hash
        }
    }

    public struct AuditResponse: Codable, Equatable, Sendable {
        /// True when no entry was edited or removed since it was written.
        public var intact: Bool
        public var entries: [AuditEntryView]
        public init(intact: Bool, entries: [AuditEntryView]) {
            self.intact = intact
            self.entries = entries
        }
    }

    public struct ErrorBody: Codable, Equatable, Sendable {
        /// Stable machine code, like "setup_code_used".
        public var error: String
        /// Plain words for a person, in English.
        public var message: String
        public init(error: String, message: String) {
            self.error = error
            self.message = message
        }
    }
}
