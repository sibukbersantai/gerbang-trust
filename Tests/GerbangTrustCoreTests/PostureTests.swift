import XCTest
@testable import GerbangTrustCore

final class PostureTests: XCTestCase {
    func testParsesVersions() {
        XCTAssertEqual(OSVersion("18"), OSVersion(18, 0, 0))
        XCTAssertEqual(OSVersion("17.6.1"), OSVersion(17, 6, 1))
        XCTAssertNil(OSVersion("17.x"))
        XCTAssertNil(OSVersion(""))
        XCTAssertNil(OSVersion("1.2.3.4"))
        XCTAssertTrue(OSVersion(17, 6) < OSVersion(17, 10))
    }

    func testHealthyDeviceIsTrusted() {
        let a = PostureEvaluator.assess(goodSignals(), baseline: baseline, now: t0)
        XCTAssertEqual(a.level, .trusted)
        XCTAssertEqual(a.score, 100)
        XCTAssertTrue(a.findings.isEmpty)
    }

    func testJailbreakIsUntrustedWhateverElse() {
        var s = goodSignals()
        s.jailbreakIndicators = ["/Applications/Cydia.app"]
        let a = PostureEvaluator.assess(s, baseline: baseline, now: t0)
        XCTAssertEqual(a.level, .untrusted)
        XCTAssertEqual(a.score, 0)
    }

    func testNoPasscodeIsUntrusted() {
        var s = goodSignals()
        s.hasPasscode = false
        XCTAssertEqual(PostureEvaluator.assess(s, baseline: baseline, now: t0).level, .untrusted)
    }

    func testOutdatedOSIsLimited() {
        var s = goodSignals()
        s.osVersion = OSVersion(17, 5)
        let a = PostureEvaluator.assess(s, baseline: baseline, now: t0)
        XCTAssertEqual(a.level, .limited)
        XCTAssertEqual(a.findings, [.osOutdated(current: OSVersion(17, 5), minimum: OSVersion(17, 6))])
        XCTAssertEqual(a.score, 75)
    }

    func testScreenCaptureAndStaleSignalsAreLimited() {
        var s = goodSignals(at: t0)
        s.isScreenCaptured = true
        let a = PostureEvaluator.assess(s, baseline: baseline, now: t0.addingTimeInterval(16 * 60))
        XCTAssertEqual(a.level, .limited)
        XCTAssertTrue(a.findings.contains(.screenCaptured))
        XCTAssertTrue(a.findings.contains(.staleSignals(ageSeconds: 960)))
    }

    func testMinorFindingsKeepTrustButLowerScore() {
        var s = goodSignals()
        s.biometryEnrolled = false
        s.appAttestSupported = false
        let a = PostureEvaluator.assess(s, baseline: baseline, now: t0)
        XCTAssertEqual(a.level, .trusted)
        XCTAssertEqual(a.score, 90)
    }
}
