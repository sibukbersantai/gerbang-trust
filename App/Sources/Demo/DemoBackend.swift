import Foundation
import GerbangTrustCore

/// Stands in for the identity provider and admin console so the app can be demoed
/// offline. In production these come from the server over an authenticated push channel.
struct DemoBackend {
    private var sequence: UInt64 = 0

    func makeApprovalRequest(application: String = String(localized: "Mail on a new laptop"),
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
