import XCTest
@testable import GerbangTrustCore

final class PolicyTests: XCTestCase {
    let trusted = PostureEvaluator.assess(goodSignals(), baseline: baseline, now: t0)
    var limited: PostureAssessment {
        var s = goodSignals(); s.osVersion = OSVersion(17, 0)
        return PostureEvaluator.assess(s, baseline: baseline, now: t0)
    }

    func ctx(_ host: String, _ posture: PostureAssessment, auth: Date? = t0, identity: IdentityState = .active) -> AccessContext {
        AccessContext(host: host, posture: posture, lastStrongAuth: auth, identity: identity, now: t0)
    }

    func testDomainPatterns() {
        let wild = DomainPattern("*.example.com")!
        XCTAssertTrue(wild.matches("mail.example.com"))
        XCTAssertTrue(wild.matches("A.B.EXAMPLE.COM"))
        XCTAssertFalse(wild.matches("example.com"))
        XCTAssertFalse(wild.matches("evil-example.com"))
        XCTAssertFalse(wild.matches("example.com.evil.net"))
        XCTAssertNil(DomainPattern("exa mple.com"))
        XCTAssertNil(DomainPattern("*."))
        XCTAssertNil(DomainPattern("a..b"))
    }

    func testDefaultDenyForUnknownHost() {
        let engine = PolicyEngine(rules: [rule("*.example.com", .limited)])
        XCTAssertEqual(engine.decide(ctx("other.org", trusted)), .deny(.notAllowlisted(host: "other.org")))
    }

    func testMostSpecificRuleWins() {
        let engine = PolicyEngine(rules: [
            rule("*.example.com", .limited, .open),
            rule("hr.example.com", .trusted, .strict)
        ])
        XCTAssertEqual(engine.rule(for: "hr.example.com")?.content, .strict)
        XCTAssertEqual(engine.rule(for: "wiki.example.com")?.content, .open)
    }

    func testPostureBelowMinimumIsDenied() {
        let engine = PolicyEngine(rules: [rule("hr.example.com", .trusted)])
        guard case .deny(.devicePosture(let req, let actual, _)) = engine.decide(ctx("hr.example.com", limited)) else {
            return XCTFail("expected posture deny")
        }
        XCTAssertEqual(req, .trusted)
        XCTAssertEqual(actual, .limited)
    }

    func testLimitedDeviceGetsViewOnly() {
        let engine = PolicyEngine(rules: [rule("*.example.com", .limited, .open)])
        guard case .allow(let p) = engine.decide(ctx("wiki.example.com", limited)) else { return XCTFail() }
        XCTAssertFalse(p.allowCopy)
        XCTAssertFalse(p.allowDownload)
        XCTAssertTrue(p.allowInlinePreview)
    }

    func testStepUpWhenAuthIsOld() {
        let engine = PolicyEngine(rules: [rule("pay.example.com", .trusted, auth: 300)])
        XCTAssertEqual(engine.decide(ctx("pay.example.com", trusted, auth: t0.addingTimeInterval(-301))),
                       .stepUp(.reauthenticate(maxAge: 300)))
        XCTAssertEqual(engine.decide(ctx("pay.example.com", trusted, auth: nil)),
                       .stepUp(.reauthenticate(maxAge: 300)))
        XCTAssertTrue(engine.decide(ctx("pay.example.com", trusted, auth: t0.addingTimeInterval(-60))).isAllowed)
    }

    func testLockedIdentityBeatsEverything() {
        let engine = PolicyEngine(rules: [rule("*.example.com", .untrusted, .open)])
        XCTAssertEqual(engine.decide(ctx("a.example.com", trusted, identity: .locked)), .deny(.identityLocked))
    }
}
