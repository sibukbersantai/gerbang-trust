import Foundation

/// A sign-in that needs the user's approval on this phone. Instead of a plain
/// "Approve / Deny" push (easy to tap by reflex) or a 6-digit OTP the user types,
/// the sign-in screen shows a number and the phone asks the user to pick it.
public struct ApprovalRequest: Equatable, Identifiable, Sendable {
    public let id: String
    public let application: String
    public let approximateLocation: String?
    public let createdAt: Date
    public let lifetime: TimeInterval
    /// Shown on the sign-in screen. Never shown on the phone.
    public let numberOnSignInScreen: Int
    /// Shown on the phone, in random order; exactly one equals `numberOnSignInScreen`.
    public let options: [Int]

    public init(id: String, application: String, approximateLocation: String?,
                createdAt: Date, lifetime: TimeInterval = 60,
                numberOnSignInScreen: Int, options: [Int]) {
        self.id = id
        self.application = application
        self.approximateLocation = approximateLocation
        self.createdAt = createdAt
        self.lifetime = lifetime
        self.numberOnSignInScreen = numberOnSignInScreen
        self.options = options
    }

    public func isExpired(at now: Date) -> Bool { now.timeIntervalSince(createdAt) > lifetime }
}

public enum NumberMatch {
    /// Makes a two-digit number (10–99) and `optionCount` distinct options containing it.
    public static func makeChallenge<G: RandomNumberGenerator>(optionCount: Int = 3,
                                                               using rng: inout G) -> (number: Int, options: [Int]) {
        precondition((2...9).contains(optionCount), "optionCount must be 2...9")
        let number = Int.random(in: 10...99, using: &rng)
        var options: Set<Int> = [number]
        while options.count < optionCount {
            options.insert(Int.random(in: 10...99, using: &rng))
        }
        return (number, Array(options).shuffled(using: &rng))
    }
}

public enum ApprovalOutcome: Equatable, Sendable {
    case approved
    case wrongNumber
    case expired
    case deniedByUser
    case blockedAsFatigueAttack
}

/// Detects "MFA fatigue" (push bombing): many prompts in a short window are
/// a sign that someone has the password and is hoping for a reflex tap.
public struct PromptFatigueGuard: Sendable {
    public let maxPrompts: Int
    public let window: TimeInterval
    public private(set) var recent: [Date] = []

    public init(maxPrompts: Int = 3, window: TimeInterval = 5 * 60) {
        self.maxPrompts = maxPrompts
        self.window = window
    }

    /// Records a prompt and returns false if it should be auto-blocked.
    public mutating func admit(at now: Date) -> Bool {
        recent = recent.filter { now.timeIntervalSince($0) < window }
        recent.append(now)
        return recent.count <= maxPrompts
    }
}

/// Abstracts the hardware key. On iOS this is a Secure Enclave P-256 key that
/// needs Face ID / Touch ID for each signature (App/Sources/Platform/SecureEnclaveSigner.swift).
public protocol ApprovalSigner: Sendable {
    func sign(_ message: Data) throws -> Data
    var publicKey: Data { get }
}

/// What the phone sends back. The server checks the signature with the public
/// key it registered at enrolment, so a stolen OTP seed or a copied backup
/// cannot approve anything.
public struct SignedApproval: Equatable, Sendable {
    public let requestID: String
    public let chosenNumber: Int
    public let decidedAt: Date
    public let approved: Bool
    public let signature: Data

    /// Canonical bytes that are signed: v1|id|number|unix-seconds|A or D.
    public static func message(requestID: String, chosenNumber: Int, decidedAt: Date, approved: Bool) -> Data {
        let seconds = Int64(decidedAt.timeIntervalSince1970.rounded(.down))
        return Data("v1|\(requestID)|\(chosenNumber)|\(seconds)|\(approved ? "A" : "D")".utf8)
    }

    public var message: Data {
        SignedApproval.message(requestID: requestID, chosenNumber: chosenNumber, decidedAt: decidedAt, approved: approved)
    }
}

public enum ApprovalVerifier {
    /// Evaluates the user's choice locally, then signs the result.
    /// A wrong number is still signed and sent (approved = false) so the server can alert the admin.
    public static func decide(request: ApprovalRequest,
                              chosenNumber: Int?,
                              now: Date,
                              signer: ApprovalSigner) throws -> (ApprovalOutcome, SignedApproval?) {
        if request.isExpired(at: now) { return (.expired, nil) }

        let outcome: ApprovalOutcome
        let number: Int
        if let chosen = chosenNumber {
            number = chosen
            outcome = chosen == request.numberOnSignInScreen ? .approved : .wrongNumber
        } else {
            number = 0
            outcome = .deniedByUser
        }
        let approved = outcome == .approved
        let msg = SignedApproval.message(requestID: request.id, chosenNumber: number, decidedAt: now, approved: approved)
        let signature = try signer.sign(msg)
        return (outcome, SignedApproval(requestID: request.id, chosenNumber: number,
                                        decidedAt: now, approved: approved, signature: signature))
    }
}
