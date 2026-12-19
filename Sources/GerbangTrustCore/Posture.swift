import Foundation

/// A semantic OS version such as 17.6 or 18.2.1.
public struct OSVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(_ major: Int, _ minor: Int = 0, _ patch: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// Parses "18", "18.2" or "18.2.1". Returns nil for anything else.
    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard let value = Int(part), value >= 0 else { return nil }
            numbers.append(value)
        }
        while numbers.count < 3 { numbers.append(0) }
        self.init(numbers[0], numbers[1], numbers[2])
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (lhs: OSVersion, rhs: OSVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

/// Raw signals collected on the device. The iOS app fills this in
/// (see App/Sources/Platform/PostureCollector.swift); tests build it by hand.
public struct PostureSignals: Equatable, Sendable {
    public var osVersion: OSVersion
    public var hasPasscode: Bool
    public var biometryEnrolled: Bool
    public var secureEnclaveAvailable: Bool
    public var appAttestSupported: Bool
    /// Paths or checks that suggest a jailbroken device. Empty means none found.
    public var jailbreakIndicators: [String]
    /// True while the screen is being recorded, mirrored or AirPlayed.
    public var isScreenCaptured: Bool
    public var collectedAt: Date

    public init(osVersion: OSVersion,
                hasPasscode: Bool,
                biometryEnrolled: Bool,
                secureEnclaveAvailable: Bool,
                appAttestSupported: Bool,
                jailbreakIndicators: [String] = [],
                isScreenCaptured: Bool = false,
                collectedAt: Date) {
        self.osVersion = osVersion
        self.hasPasscode = hasPasscode
        self.biometryEnrolled = biometryEnrolled
        self.secureEnclaveAvailable = secureEnclaveAvailable
        self.appAttestSupported = appAttestSupported
        self.jailbreakIndicators = jailbreakIndicators
        self.isScreenCaptured = isScreenCaptured
        self.collectedAt = collectedAt
    }
}

/// What the organisation requires of a device. Delivered by the admin console
/// in a real deployment; hard-coded in the demo.
public struct PostureBaseline: Equatable, Sendable {
    public var minimumOS: OSVersion
    public var requirePasscode: Bool
    public var requireSecureEnclave: Bool
    /// Signals older than this are treated as unknown, so the device drops to `.limited`.
    public var maxSignalAge: TimeInterval

    public init(minimumOS: OSVersion,
                requirePasscode: Bool = true,
                requireSecureEnclave: Bool = true,
                maxSignalAge: TimeInterval = 15 * 60) {
        self.minimumOS = minimumOS
        self.requirePasscode = requirePasscode
        self.requireSecureEnclave = requireSecureEnclave
        self.maxSignalAge = maxSignalAge
    }
}

public enum TrustLevel: Int, Comparable, Sendable, CaseIterable {
    case untrusted = 0
    case limited = 1
    case trusted = 2

    public static func < (lhs: TrustLevel, rhs: TrustLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum PostureFinding: Equatable, Hashable, Sendable {
    case jailbreakSuspected
    case noPasscode
    case osOutdated(current: OSVersion, minimum: OSVersion)
    case noSecureEnclave
    case screenCaptured
    case staleSignals(ageSeconds: Int)
    case noBiometry
    case appAttestUnavailable

    /// How much the finding lowers the 0–100 score.
    public var penalty: Int {
        switch self {
        case .jailbreakSuspected: return 100
        case .noPasscode: return 60
        case .osOutdated: return 25
        case .noSecureEnclave: return 25
        case .screenCaptured: return 15
        case .staleSignals: return 15
        case .noBiometry: return 5
        case .appAttestUnavailable: return 5
        }
    }

    /// The worst trust level a device can have while this finding stands.
    public var ceiling: TrustLevel {
        switch self {
        case .jailbreakSuspected, .noPasscode: return .untrusted
        case .osOutdated, .noSecureEnclave, .screenCaptured, .staleSignals: return .limited
        case .noBiometry, .appAttestUnavailable: return .trusted
        }
    }
}

public struct PostureAssessment: Equatable, Sendable {
    public let level: TrustLevel
    public let score: Int
    public let findings: [PostureFinding]
    public let evaluatedAt: Date
}

/// Turns raw signals into a trust level. Pure and deterministic, so it can run
/// on every navigation and every signal change (continuous evaluation),
/// not just once at certificate-install time.
public enum PostureEvaluator {
    public static func assess(_ signals: PostureSignals,
                              baseline: PostureBaseline,
                              now: Date) -> PostureAssessment {
        var findings: [PostureFinding] = []

        if !signals.jailbreakIndicators.isEmpty { findings.append(.jailbreakSuspected) }
        if baseline.requirePasscode && !signals.hasPasscode { findings.append(.noPasscode) }
        if signals.osVersion < baseline.minimumOS {
            findings.append(.osOutdated(current: signals.osVersion, minimum: baseline.minimumOS))
        }
        if baseline.requireSecureEnclave && !signals.secureEnclaveAvailable { findings.append(.noSecureEnclave) }
        if signals.isScreenCaptured { findings.append(.screenCaptured) }
        let age = now.timeIntervalSince(signals.collectedAt)
        if age > baseline.maxSignalAge { findings.append(.staleSignals(ageSeconds: Int(age))) }
        if !signals.biometryEnrolled { findings.append(.noBiometry) }
        if !signals.appAttestSupported { findings.append(.appAttestUnavailable) }

        let level = findings.map(\.ceiling).min() ?? .trusted
        let score = max(0, 100 - findings.reduce(0) { $0 + $1.penalty })
        return PostureAssessment(level: level, score: score, findings: findings, evaluatedAt: now)
    }
}
