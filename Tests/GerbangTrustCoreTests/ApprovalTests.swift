import XCTest
@testable import GerbangTrustCore

final class ApprovalTests: XCTestCase {
    func testChallengeHasDistinctOptionsContainingNumber() {
        var rng = SplitMix64(state: 42)
        for _ in 0..<500 {
            let (n, options) = NumberMatch.makeChallenge(optionCount: 3, using: &rng)
            XCTAssertTrue((10...99).contains(n))
            XCTAssertEqual(options.count, 3)
            XCTAssertEqual(Set(options).count, 3)
            XCTAssertTrue(options.contains(n))
        }
    }

    func request(at date: Date = t0) -> ApprovalRequest {
        ApprovalRequest(id: "req-1", application: "Mail", approximateLocation: "Tokyo",
                        createdAt: date, lifetime: 60, numberOnSignInScreen: 42, options: [17, 42, 88])
    }

    func testCorrectNumberIsApprovedAndSigned() throws {
        let (outcome, signed) = try ApprovalVerifier.decide(request: request(), chosenNumber: 42,
                                                            now: t0.addingTimeInterval(10), signer: ReversingSigner())
        XCTAssertEqual(outcome, .approved)
        let s = try XCTUnwrap(signed)
        XCTAssertTrue(s.approved)
        XCTAssertEqual(String(decoding: s.message, as: UTF8.self), "v1|req-1|42|1800000010|A")
        XCTAssertEqual(s.signature, Data(s.message.reversed()))
    }

    func testWrongNumberIsSignedAsDenial() throws {
        let (outcome, signed) = try ApprovalVerifier.decide(request: request(), chosenNumber: 17,
                                                            now: t0, signer: ReversingSigner())
        XCTAssertEqual(outcome, .wrongNumber)
        XCTAssertEqual(signed?.approved, false)
    }

    func testExpiredRequestIsNotSigned() throws {
        let (outcome, signed) = try ApprovalVerifier.decide(request: request(), chosenNumber: 42,
                                                            now: t0.addingTimeInterval(61), signer: ReversingSigner())
        XCTAssertEqual(outcome, .expired)
        XCTAssertNil(signed)
    }

    func testFatigueGuardBlocksBursts() {
        var guardrail = PromptFatigueGuard(maxPrompts: 3, window: 300)
        XCTAssertTrue(guardrail.admit(at: t0))
        XCTAssertTrue(guardrail.admit(at: t0.addingTimeInterval(10)))
        XCTAssertTrue(guardrail.admit(at: t0.addingTimeInterval(20)))
        XCTAssertFalse(guardrail.admit(at: t0.addingTimeInterval(30)))
        // After the window passes, prompts are allowed again.
        XCTAssertTrue(guardrail.admit(at: t0.addingTimeInterval(400)))
    }
}
