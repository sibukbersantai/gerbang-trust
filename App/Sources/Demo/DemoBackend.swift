import Foundation
import GerbangTrustCore

/// Stands in for the identity provider and admin console so the app can be demoed
/// offline. In production these come from the server over an authenticated push channel.
struct DemoBackend {
    private var sequence: UInt64 = 0

    /// Policy an admin would configure. Public sites are used so the demo works anywhere.
    static let rules: [AccessRule] = [
        // Low-risk knowledge base: works on a limited device, but view-only there.
        AccessRule(pattern: DomainPattern("*.wikipedia.org")!, minimumTrust: .limited, content: .open),
        // Sensitive docs: trusted devices only, never copy or download.
        AccessRule(pattern: DomainPattern("developer.apple.com")!, minimumTrust: .trusted, content: .strict),
        // "Finance" app: trusted device plus Face ID within the last 5 minutes.
        AccessRule(pattern: DomainPattern("www.apple.com")!, minimumTrust: .trusted, maxAuthAge: 300, content: .strict)
    ]

    static let baseline = PostureBaseline(minimumOS: OSVersion(17, 6))

    struct WorkspaceLink: Identifiable {
        let title: String
        let url: URL
        var id: URL { url }
    }

    static let workspace: [WorkspaceLink] = [
        WorkspaceLink(title: "Knowledge base", url: URL(string: "https://en.wikipedia.org/wiki/Zero_trust_architecture")!),
        WorkspaceLink(title: "Engineering docs", url: URL(string: "https://developer.apple.com/documentation/cryptokit")!),
        WorkspaceLink(title: "Finance (needs Face ID)", url: URL(string: "https://www.apple.com/")!),
        WorkspaceLink(title: "Not on the allowlist", url: URL(string: "https://example.com/")!)
    ]

    func makeApprovalRequest(application: String = "Mail on a new laptop",
                             location: String = "Tokyo, JP", now: Date = Date()) -> ApprovalRequest {
        var rng = SystemRandomNumberGenerator()
        let (number, options) = NumberMatch.makeChallenge(optionCount: 3, using: &rng)
        return ApprovalRequest(id: UUID().uuidString, application: application, approximateLocation: location,
                               createdAt: now, lifetime: 60, numberOnSignInScreen: number, options: options)
    }

    mutating func event(_ kind: RevocationEvent.Kind, now: Date = Date()) -> RevocationEvent {
        sequence += 1
        return RevocationEvent(sequence: sequence, kind: kind, issuedAt: now)
    }
}
