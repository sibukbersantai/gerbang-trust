import XCTest
@testable import GerbangTrustCore

final class SessionGuardTests: XCTestCase {
    func testIdentityLockTerminatesAndWipes() {
        var g = SessionGuard(initialPolicy: .open)
        let action = g.apply(RevocationEvent(sequence: 1, kind: .identityLocked, issuedAt: t0))
        guard case .terminate(let wipe, _) = action else { return XCTFail() }
        XCTAssertTrue(wipe)
        XCTAssertEqual(g.identity, .locked)
    }

    func testReplayedOrOldEventsAreIgnored() {
        var g = SessionGuard(initialPolicy: .open)
        _ = g.apply(RevocationEvent(sequence: 5, kind: .identityLocked, issuedAt: t0))
        // An attacker replays an old unlock: ignored, the account stays locked.
        XCTAssertEqual(g.apply(RevocationEvent(sequence: 4, kind: .identityUnlocked, issuedAt: t0)), .keep)
        XCTAssertEqual(g.identity, .locked)
        XCTAssertEqual(g.apply(RevocationEvent(sequence: 6, kind: .identityUnlocked, issuedAt: t0)), .keep)
        XCTAssertEqual(g.identity, .active)
    }

    func testUnlockDoesNotReviveRevokedDevice() {
        var g = SessionGuard(initialPolicy: .open)
        _ = g.apply(RevocationEvent(sequence: 1, kind: .deviceRevoked, issuedAt: t0))
        _ = g.apply(RevocationEvent(sequence: 2, kind: .identityUnlocked, issuedAt: t0))
        let engine = PolicyEngine(rules: [rule("*.example.com", .untrusted, .open)])
        let posture = PostureEvaluator.assess(goodSignals(), baseline: baseline, now: t0)
        let action = g.reevaluate(engine: engine, context: AccessContext(host: "a.example.com", posture: posture,
                                                                          lastStrongAuth: t0, identity: .active, now: t0))
        guard case .terminate = action else { return XCTFail("revoked device must stay out") }
    }

    func testScreenRecordingTightensOpenPageImmediately() {
        let engine = PolicyEngine(rules: [rule("*.example.com", .limited, .open)])
        var g = SessionGuard(initialPolicy: .open)
        var s = goodSignals()
        s.isScreenCaptured = true
        let posture = PostureEvaluator.assess(s, baseline: baseline, now: t0)
        let action = g.reevaluate(engine: engine, context: AccessContext(host: "a.example.com", posture: posture,
                                                                         lastStrongAuth: t0, identity: .active, now: t0))
        guard case .applyPolicy(let p) = action else { return XCTFail() }
        XCTAssertFalse(p.allowScreenCapture)
        XCTAssertFalse(p.allowCopy)
        // Same posture again: nothing to change.
        XCTAssertEqual(g.reevaluate(engine: engine, context: AccessContext(host: "a.example.com", posture: posture,
                                                                           lastStrongAuth: t0, identity: .active, now: t0)), .keep)
    }
}
