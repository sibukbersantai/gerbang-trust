import Foundation

/// A host pattern: "mail.example.com" (exact) or "*.example.com"
/// (any subdomain, not the apex itself).
public struct DomainPattern: Hashable, Sendable, CustomStringConvertible {
    public let raw: String
    private let isWildcard: Bool
    private let base: String

    public init?(_ pattern: String) {
        let lowered = pattern.lowercased().trimmingCharacters(in: .whitespaces)
        if lowered.hasPrefix("*.") {
            let rest = String(lowered.dropFirst(2))
            guard DomainPattern.isValidHost(rest) else { return nil }
            isWildcard = true
            base = rest
        } else {
            guard DomainPattern.isValidHost(lowered) else { return nil }
            isWildcard = false
            base = lowered
        }
        raw = lowered
    }

    public func matches(_ host: String) -> Bool {
        let host = host.lowercased()
        if isWildcard { return host.hasSuffix("." + base) }
        return host == base
    }

    /// Higher is more specific. Exact patterns beat wildcards of the same base.
    public var specificity: Int {
        base.split(separator: ".").count * 2 + (isWildcard ? 0 : 1)
    }

    public var description: String { raw }

    private static func isValidHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253, !host.hasPrefix("."), !host.hasSuffix(".") else { return false }
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-.")
        return host.allSatisfy { allowed.contains($0) } && !host.contains("..")
    }
}

/// What a user may do with content inside the secure browser.
public struct ContentPolicy: Equatable, Hashable, Sendable {
    public var allowCopy: Bool
    public var allowDownload: Bool
    /// View-only preview of attachments (PDF, images, Office files) inside the browser.
    public var allowInlinePreview: Bool
    public var allowPrint: Bool
    public var allowScreenCapture: Bool

    public init(allowCopy: Bool, allowDownload: Bool, allowInlinePreview: Bool,
                allowPrint: Bool, allowScreenCapture: Bool) {
        self.allowCopy = allowCopy
        self.allowDownload = allowDownload
        self.allowInlinePreview = allowInlinePreview
        self.allowPrint = allowPrint
        self.allowScreenCapture = allowScreenCapture
    }

    public static let strict = ContentPolicy(allowCopy: false, allowDownload: false, allowInlinePreview: true,
                                             allowPrint: false, allowScreenCapture: false)
    public static let open = ContentPolicy(allowCopy: true, allowDownload: true, allowInlinePreview: true,
                                           allowPrint: true, allowScreenCapture: true)

    /// A device at `.limited` keeps view-only access but loses every way to take data out.
    public func tightened(for level: TrustLevel) -> ContentPolicy {
        guard level < .trusted else { return self }
        return ContentPolicy(allowCopy: false, allowDownload: false, allowInlinePreview: allowInlinePreview,
                             allowPrint: false, allowScreenCapture: false)
    }
}

public struct AccessRule: Equatable, Sendable {
    public var pattern: DomainPattern
    public var minimumTrust: TrustLevel
    /// If set, the user must have passed a strong (biometric + device key) check this recently.
    public var maxAuthAge: TimeInterval?
    public var content: ContentPolicy

    public init(pattern: DomainPattern, minimumTrust: TrustLevel,
                maxAuthAge: TimeInterval? = nil, content: ContentPolicy) {
        self.pattern = pattern
        self.minimumTrust = minimumTrust
        self.maxAuthAge = maxAuthAge
        self.content = content
    }
}

public enum IdentityState: Equatable, Sendable {
    case active
    case locked
    case revoked
}

public struct AccessContext: Sendable {
    public var host: String
    public var posture: PostureAssessment
    public var lastStrongAuth: Date?
    public var identity: IdentityState
    public var now: Date

    public init(host: String, posture: PostureAssessment, lastStrongAuth: Date?,
                identity: IdentityState, now: Date) {
        self.host = host
        self.posture = posture
        self.lastStrongAuth = lastStrongAuth
        self.identity = identity
        self.now = now
    }
}

public enum DenyReason: Equatable, Sendable {
    case identityLocked
    case notAllowlisted(host: String)
    case devicePosture(required: TrustLevel, actual: TrustLevel, findings: [PostureFinding])
}

public enum StepUpReason: Equatable, Sendable {
    case reauthenticate(maxAge: TimeInterval)
}

public enum AccessDecision: Equatable, Sendable {
    case allow(ContentPolicy)
    case stepUp(StepUpReason)
    case deny(DenyReason)

    public var isAllowed: Bool {
        if case .allow = self { return true }
        return false
    }
}

/// Decides every navigation. Default is deny: a host not covered by a rule is blocked.
public struct PolicyEngine: Sendable {
    public var rules: [AccessRule]

    public init(rules: [AccessRule]) { self.rules = rules }

    public func rule(for host: String) -> AccessRule? {
        rules.filter { $0.pattern.matches(host) }
             .max { $0.pattern.specificity < $1.pattern.specificity }
    }

    public func decide(_ ctx: AccessContext) -> AccessDecision {
        guard ctx.identity == .active else { return .deny(.identityLocked) }
        guard let rule = rule(for: ctx.host) else { return .deny(.notAllowlisted(host: ctx.host.lowercased())) }

        if ctx.posture.level < rule.minimumTrust {
            return .deny(.devicePosture(required: rule.minimumTrust,
                                        actual: ctx.posture.level,
                                        findings: ctx.posture.findings))
        }
        if let maxAge = rule.maxAuthAge {
            guard let last = ctx.lastStrongAuth, ctx.now.timeIntervalSince(last) <= maxAge else {
                return .stepUp(.reauthenticate(maxAge: maxAge))
            }
        }
        return .allow(rule.content.tightened(for: ctx.posture.level))
    }
}
