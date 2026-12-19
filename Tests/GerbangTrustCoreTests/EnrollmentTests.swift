import XCTest
@testable import GerbangTrustCore

final class EnrollmentTests: XCTestCase {
    func parse(_ s: String, org: String? = "acme.example") -> Result<EnrollmentPayload, EnrollmentError> {
        EnrollmentParser.parse(s, defaultOrganisation: org, now: t0)
    }

    func testLinkParses() throws {
        let p = try parse("gerbang://enroll?v=1&org=Acme.Example&code=k7qd-2m9x&exp=1800003600").get()
        XCTAssertEqual(p, EnrollmentPayload(organisation: "acme.example", code: "K7QD2M9X",
                                            expiresAt: Date(timeIntervalSince1970: 1_800_003_600)))
    }

    func testUniversalLinkTakesOrganisationFromHost() throws {
        let p = try parse("https://corp.example/.well-known/gerbang/enroll?v=1&code=K7QD2M9X").get()
        XCTAssertEqual(p.organisation, "corp.example")
    }

    func testTypedCodeIsForgiving() throws {
        XCTAssertEqual(try parse(" k7qd 2m9x ").get().code, "K7QD2M9X")
        XCTAssertEqual(EnrollmentParser.normaliseCode("O0IL-1111"), "00111111")
        XCTAssertNil(EnrollmentParser.normaliseCode("K7QD2M9"))
        XCTAssertNil(EnrollmentParser.normaliseCode("K7QD-2M9U"))
    }

    func testWrongQRsGetSpecificErrors() {
        XCTAssertEqual(parse("otpauth://totp/Acme:yuda?secret=JBSWY3DPEHPK3PXP"), .failure(.isOneTimePasswordQR))
        XCTAssertEqual(parse("https://mail.example.com/inbox"), .failure(.isOrdinaryWebLink(host: "mail.example.com")))
        XCTAssertEqual(parse("gerbang://enroll?v=2&org=a.b&code=K7QD2M9X"), .failure(.unsupportedVersion(2)))
        XCTAssertEqual(parse("gerbang://enroll?v=1&org=a.b"), .failure(.missingField("code")))
        XCTAssertEqual(parse("gerbang://enroll?v=1&org=a.b&code=K7QD2M9X&exp=1700000000"),
                       .failure(.expired(Date(timeIntervalSince1970: 1_700_000_000))))
        XCTAssertEqual(parse("K7QD-2M"), .failure(.badCode))
        XCTAssertEqual(parse("   "), .failure(.empty))
        XCTAssertEqual(parse("{\"hello\": \"world\", \"this\": \"is json\"}"), .failure(.unrecognised))
    }

    func testTypedCodeNeedsAnOrganisation() {
        XCTAssertEqual(parse("K7QD2M9X", org: nil), .failure(.missingField("org")))
    }

    func testEveryErrorHasWords() {
        let all: [EnrollmentError] = [.empty, .isOneTimePasswordQR, .isOrdinaryWebLink(host: "x.y"), .unsupportedVersion(9),
                                      .missingField("v"), .badCode, .expired(t0), .unrecognised,
                                      .alreadyUsed, .accountLocked, .cantReachServer(host: "x.y")]
        for e in all {
            XCTAssertFalse(e.title.isEmpty)
            XCTAssertFalse(e.remedy.isEmpty)
            XCTAssertFalse(e.remedy.lowercased().contains("authseed"))
        }
    }

    func testRenewalWarning() {
        let state = EnrollmentState.enrolled(organisation: "a.b", deviceID: "d1", expiresAt: t0.addingTimeInterval(3 * 86_400))
        XCTAssertTrue(state.needsRenewal(now: t0))
        XCTAssertFalse(state.needsRenewal(now: t0, warnWindow: 86_400))
        XCTAssertTrue(state.isActive(now: t0))
        XCTAssertFalse(state.isActive(now: t0.addingTimeInterval(4 * 86_400)))
        XCTAssertFalse(EnrollmentState.notEnrolled.needsRenewal(now: t0))
    }

    func testStateRoundTripsThroughJSON() throws {
        let states: [EnrollmentState] = [.notEnrolled, .pendingApproval(organisation: "a.b", requestedAt: t0),
                                         .enrolled(organisation: "a.b", deviceID: "d", expiresAt: t0), .denied(organisation: "a.b")]
        for s in states {
            let data = try JSONEncoder().encode(s)
            XCTAssertEqual(try JSONDecoder().decode(EnrollmentState.self, from: data), s)
        }
    }
}
