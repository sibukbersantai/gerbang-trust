import XCTest
@testable import GerbangTrustCore

final class PolicyDocumentTests: XCTestCase {
    func testSampleCompiles() throws {
        let c = try PolicyDocument.sample.compile().get()
        XCTAssertEqual(c.engine.rules.count, 3)
        XCTAssertEqual(c.baseline.minimumOS, OSVersion(17, 6))
        XCTAssertEqual(c.workspace.count, 4)
        XCTAssertTrue(c.appLock.required)
    }

    func testJSONRoundTripAndManagedOverride() throws {
        var doc = PolicyDocument.sample
        doc.organisation = "corp.example"
        doc.rules = [.init(pattern: "*.corp.example", minimumTrust: "trusted", maxAuthAgeSeconds: 600,
                           content: .init(copy: false, download: false, preview: true, print: false, screenCapture: false))]
        let data = try JSONEncoder().encode(doc)
        let (compiled, problem) = PolicyDocument.resolve(managed: data, fallback: .sample)
        XCTAssertNil(problem)
        XCTAssertEqual(compiled.organisation, "corp.example")
        XCTAssertEqual(compiled.engine.rule(for: "wiki.corp.example")?.maxAuthAge, 600)
    }

    func testBadManagedPolicyFallsBackAndReportsWhy() {
        var doc = PolicyDocument.sample
        doc.rules[0].pattern = "not a host"
        let data = try! JSONEncoder().encode(doc)
        let (compiled, problem) = PolicyDocument.resolve(managed: data, fallback: .sample)
        XCTAssertEqual(problem, .badPattern("not a host"))
        XCTAssertEqual(compiled.organisation, "demo.gerbang.dev")

        let (_, garbage) = PolicyDocument.resolve(managed: Data("{".utf8), fallback: .sample)
        guard case .unreadable = garbage else { return XCTFail("expected unreadable") }
    }

    func testValidationCatchesEachField() {
        func problem(_ edit: (inout PolicyDocument) -> Void) -> PolicyDocument.Problem? {
            var d = PolicyDocument.sample
            edit(&d)
            if case .failure(let p) = d.compile() { return p }
            return nil
        }
        XCTAssertEqual(problem { $0.version = 2 }, .unsupportedVersion(2))
        XCTAssertEqual(problem { $0.rules = [] }, .noRules)
        XCTAssertEqual(problem { $0.rules[0].minimumTrust = "super" }, .badTrustLevel("super"))
        XCTAssertEqual(problem { $0.baseline.minimumOS = "seventeen" }, .badOSVersion("seventeen"))
        XCTAssertEqual(problem { $0.workspace[0].url = "http://insecure.example" }, .badBookmark("http://insecure.example"))
        XCTAssertEqual(problem { $0.rules[0].maxAuthAgeSeconds = -1 }, .negativeNumber("maxAuthAgeSeconds"))
        XCTAssertNil(problem { _ in })
    }

    func testAppLock() {
        let lock = AppLockPolicy(required: true, grace: 60)
        XCTAssertTrue(lock.shouldLock(backgroundedAt: nil, now: t0))
        XCTAssertFalse(lock.shouldLock(backgroundedAt: t0, now: t0.addingTimeInterval(59)))
        XCTAssertTrue(lock.shouldLock(backgroundedAt: t0, now: t0.addingTimeInterval(60)))
        XCTAssertFalse(AppLockPolicy(required: false, grace: 0).shouldLock(backgroundedAt: nil, now: t0))
    }
}
