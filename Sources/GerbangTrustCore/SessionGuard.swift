import Foundation

/// A push from the admin side: lock an ID, revoke this device, or end one session.
/// Sequence numbers are issued by the server and must only go up, so a replayed
/// or reordered event can never undo a lock.
public struct RevocationEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case identityLocked
        case identityUnlocked
        case deviceRevoked
        case sessionRevoked
    }

    public let sequence: UInt64
    public let kind: Kind
    public let issuedAt: Date

    public init(sequence: UInt64, kind: Kind, issuedAt: Date) {
        self.sequence = sequence
        self.kind = kind
        self.issuedAt = issuedAt
    }
}

public enum SessionAction: Equatable, Sendable {
    case keep
    /// Keep the page but switch to this content policy right away (tighter or looser).
    case applyPolicy(ContentPolicy)
    /// End the session. `wipe` means delete cookies, cached files and the device key.
    case terminate(wipe: Bool, reason: String)
}

/// Continuous access evaluation for an open session. Feed it posture changes
/// and revocation events; it tells the UI what to do immediately.
public struct SessionGuard: Sendable {
    public private(set) var identity: IdentityState = .active
    public private(set) var deviceRevoked = false
    public private(set) var lastSequence: UInt64 = 0
    public private(set) var currentPolicy: ContentPolicy

    public init(initialPolicy: ContentPolicy) {
        currentPolicy = initialPolicy
    }

    /// Applies a server event. Events at or below the last seen sequence are ignored.
    public mutating func apply(_ event: RevocationEvent) -> SessionAction {
        guard event.sequence > lastSequence else { return .keep }
        lastSequence = event.sequence

        switch event.kind {
        case .identityLocked:
            identity = .locked
            return .terminate(wipe: true, reason: "Your account was locked by your administrator.")
        case .identityUnlocked:
            // Unlocking never revives a revoked device, and never reopens a session by itself:
            // the user signs in again.
            if identity == .locked { identity = .active }
            return .keep
        case .deviceRevoked:
            deviceRevoked = true
            return .terminate(wipe: true, reason: "This device's access was revoked.")
        case .sessionRevoked:
            return .terminate(wipe: false, reason: "This session was signed out remotely.")
        }
    }

    /// Re-checks the open page after posture changes (for example, screen recording starts).
    public mutating func reevaluate(engine: PolicyEngine, context: AccessContext) -> SessionAction {
        var ctx = context
        ctx.identity = deviceRevoked ? .revoked : identity
        switch engine.decide(ctx) {
        case .allow(let policy):
            guard policy != currentPolicy else { return .keep }
            currentPolicy = policy
            return .applyPolicy(policy)
        case .stepUp:
            return .terminate(wipe: false, reason: "Please confirm it's you to continue.")
        case .deny(let reason):
            let wipe: Bool
            if case .identityLocked = reason { wipe = true } else { wipe = false }
            return .terminate(wipe: wipe, reason: "Access to this site is no longer allowed on this device.")
        }
    }
}
