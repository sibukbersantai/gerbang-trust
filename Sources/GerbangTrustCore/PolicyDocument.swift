import Foundation

/// The admin's policy as JSON. On a managed iPhone it arrives through MDM
/// Managed App Configuration (the `com.apple.configuration.managed` dictionary, key `policy`),
/// so IT changes it centrally instead of assigning a policy device by device.
/// Every field is validated; a bad document falls back to the built-in default.
public struct PolicyDocument: Codable, Equatable, Sendable {
    public struct Content: Codable, Equatable, Sendable {
        public var copy: Bool
        public var download: Bool
        public var preview: Bool
        public var print: Bool
        public var screenCapture: Bool

        public init(copy: Bool, download: Bool, preview: Bool, print: Bool, screenCapture: Bool) {
            self.copy = copy
            self.download = download
            self.preview = preview
            self.print = print
            self.screenCapture = screenCapture
        }

        var policy: ContentPolicy {
            ContentPolicy(allowCopy: copy, allowDownload: download, allowInlinePreview: preview,
                          allowPrint: print, allowScreenCapture: screenCapture)
        }
    }

    public struct Rule: Codable, Equatable, Sendable {
        public var pattern: String
        public var minimumTrust: String          // "untrusted" | "limited" | "trusted"
        public var maxAuthAgeSeconds: Int?
        public var content: Content
    }

    public struct Baseline: Codable, Equatable, Sendable {
        public var minimumOS: String
        public var requirePasscode: Bool
        public var requireSecureEnclave: Bool
        public var maxSignalAgeSeconds: Int
    }

    public struct Bookmark: Codable, Equatable, Sendable {
        public var title: String
        public var url: String
    }

    public struct AppLock: Codable, Equatable, Sendable {
        public var required: Bool
        public var graceSeconds: Int
    }

    public var version: Int
    public var organisation: String
    public var rules: [Rule]
    public var baseline: Baseline
    public var workspace: [Bookmark]
    public var appLock: AppLock
    public var clearClipboardOnBackground: Bool
    public var allowCamera: Bool
    public var allowLocation: Bool

    public enum Problem: Error, Equatable, Sendable {
        case unreadable(String)
        case unsupportedVersion(Int)
        case badPattern(String)
        case badTrustLevel(String)
        case badOSVersion(String)
        case badBookmark(String)
        case noRules
        case negativeNumber(String)
    }

    /// A validated, ready-to-use policy.
    public struct Compiled: Sendable {
        public let organisation: String
        public let engine: PolicyEngine
        public let baseline: PostureBaseline
        public let workspace: [(title: String, url: URL)]
        public let appLock: AppLockPolicy
        public let clearClipboardOnBackground: Bool
        public let allowCamera: Bool
        public let allowLocation: Bool
    }

    public static func decode(_ data: Data) -> Result<PolicyDocument, Problem> {
        do { return .success(try JSONDecoder().decode(PolicyDocument.self, from: data)) }
        catch { return .failure(.unreadable(String(describing: error).prefix(200).description)) }
    }

    public func compile() -> Result<Compiled, Problem> {
        guard version == 1 else { return .failure(.unsupportedVersion(version)) }
        guard !rules.isEmpty else { return .failure(.noRules) }

        var compiledRules: [AccessRule] = []
        for rule in rules {
            guard let pattern = DomainPattern(rule.pattern) else { return .failure(.badPattern(rule.pattern)) }
            guard let level = TrustLevel(name: rule.minimumTrust) else { return .failure(.badTrustLevel(rule.minimumTrust)) }
            if let age = rule.maxAuthAgeSeconds, age < 0 { return .failure(.negativeNumber("maxAuthAgeSeconds")) }
            compiledRules.append(AccessRule(pattern: pattern, minimumTrust: level,
                                            maxAuthAge: rule.maxAuthAgeSeconds.map(TimeInterval.init),
                                            content: rule.content.policy))
        }
        guard let minimumOS = OSVersion(baseline.minimumOS) else { return .failure(.badOSVersion(baseline.minimumOS)) }
        guard baseline.maxSignalAgeSeconds >= 0, appLock.graceSeconds >= 0 else { return .failure(.negativeNumber("seconds")) }

        var bookmarks: [(title: String, url: URL)] = []
        for item in workspace {
            guard let url = URL(string: item.url), url.scheme?.lowercased() == "https", url.host != nil,
                  !item.title.isEmpty else { return .failure(.badBookmark(item.url)) }
            bookmarks.append((item.title, url))
        }

        return .success(Compiled(
            organisation: organisation,
            engine: PolicyEngine(rules: compiledRules),
            baseline: PostureBaseline(minimumOS: minimumOS, requirePasscode: baseline.requirePasscode,
                                      requireSecureEnclave: baseline.requireSecureEnclave,
                                      maxSignalAge: TimeInterval(baseline.maxSignalAgeSeconds)),
            workspace: bookmarks,
            appLock: AppLockPolicy(required: appLock.required, grace: TimeInterval(appLock.graceSeconds)),
            clearClipboardOnBackground: clearClipboardOnBackground,
            allowCamera: allowCamera,
            allowLocation: allowLocation))
    }

    /// Picks the managed policy if it is present and valid, otherwise the bundled default.
    /// Returns the problem too, so the app can show "Your IT policy couldn't be read" instead of failing silently.
    public static func resolve(managed: Data?, fallback: PolicyDocument) -> (Compiled, Problem?) {
        // The bundled default is validated by tests, so a failure here is a programming error.
        let fallbackCompiled = try! fallback.compile().get()
        guard let managed else { return (fallbackCompiled, nil) }
        switch decode(managed).flatMap({ $0.compile() }) {
        case .success(let compiled): return (compiled, nil)
        case .failure(let problem): return (fallbackCompiled, problem)
        }
    }
}

extension TrustLevel {
    public init?(name: String) {
        switch name.lowercased() {
        case "untrusted": self = .untrusted
        case "limited": self = .limited
        case "trusted": self = .trusted
        default: return nil
        }
    }
}

/// When the app asks for Face ID / passcode again.
public struct AppLockPolicy: Equatable, Sendable {
    public var required: Bool
    /// How long the app may sit in the background before it locks.
    public var grace: TimeInterval

    public init(required: Bool, grace: TimeInterval) {
        self.required = required
        self.grace = grace
    }

    public func shouldLock(backgroundedAt: Date?, now: Date) -> Bool {
        guard required else { return false }
        guard let backgroundedAt else { return true } // cold start
        return now.timeIntervalSince(backgroundedAt) >= grace
    }
}
