import Foundation
import GerbangTrustCore
import Hummingbird
import HummingbirdTesting
import NIOCore
import XCTest
@testable import GerbangServer

final class HTTPTests: XCTestCase {
    func makeApp(_ service: GerbangService) -> some ApplicationProtocol {
        Application(router: GerbangRoutes.makeRouter(service: service))
    }

    func body<T: Encodable>(_ value: T) throws -> ByteBuffer {
        ByteBuffer(bytes: Array(try JSONEncoder().encode(value)))
    }

    func decode<T: Decodable>(_ type: T.Type, _ buffer: ByteBuffer) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(buffer.readableBytesView))
    }

    func bearer(_ token: String) -> HTTPFields { [.authorization: "Bearer \(token)", .contentType: "application/json"] }

    func testWholeFlowOverHTTP() async throws {
        let service = try GerbangService(config: makeConfig())
        try await makeApp(service).test(.router) { client in
            let health = try await client.execute(uri: "/healthz", method: .get)
            XCTAssertEqual(health.status, .ok)

            // Admin makes a setup code.
            let codeResponse = try await client.execute(uri: "/v1/admin/setup-codes", method: .post,
                                                        headers: bearer(adminToken),
                                                        body: try body(GerbangAPI.SetupCodeRequest(user: "alice")))
            XCTAssertEqual(codeResponse.status.code, 201)
            let code = try decode(GerbangAPI.SetupCodeResponse.self, codeResponse.body)
            XCTAssertTrue(String(buffer: codeResponse.body).contains("\"link\":\"gerbang://enroll?"))

            // The phone enrols with it.
            var phone = TestPhone()
            let enrolResponse = try await client.execute(uri: "/v1/enroll", method: .post,
                                                         headers: [.contentType: "application/json"],
                                                         body: try body(GerbangAPI.EnrollRequest(code: code.code, publicKey: phone.publicKeyBase64,
                                                                                                 deviceName: "iPhone", platform: "iOS")))
            XCTAssertEqual(enrolResponse.status.code, 201)
            let enrolled = try decode(GerbangAPI.EnrollResponse.self, enrolResponse.body)
            phone.token = enrolled.deviceToken

            // A sign-in asks for approval.
            let create = try await client.execute(uri: "/v1/approvals", method: .post, headers: bearer(adminToken),
                                                  body: try body(GerbangAPI.ApprovalCreateRequest(user: "alice", application: "Mail")))
            let approval = try decode(GerbangAPI.ApprovalCreateResponse.self, create.body)
            XCTAssertEqual(approval.status, .pending)

            // The phone sees it in its event feed.
            let feed = try await client.execute(uri: "/v1/device/events?after=0", method: .get, headers: bearer(phone.token))
            let events = try decode(GerbangAPI.EventsResponse.self, feed.body)
            XCTAssertEqual(events.events.first?.approval?.id, approval.id)

            // The person picks the number; the phone signs the answer.
            let answer = try phone.answer(approval.id, number: approval.numberToShow!, at: Date())
            let answered = try await client.execute(uri: "/v1/device/approvals/\(approval.id)", method: .post,
                                                    headers: bearer(phone.token), body: try body(answer))
            XCTAssertEqual(try decode(GerbangAPI.ApprovalStatusResponse.self, answered.body).status, .approved)

            let status = try await client.execute(uri: "/v1/approvals/\(approval.id)", method: .get, headers: bearer(adminToken))
            XCTAssertEqual(try decode(GerbangAPI.ApprovalStatusResponse.self, status.body).status, .approved)

            // IT locks the account; the phone is told on its next poll.
            let lock = try await client.execute(uri: "/v1/admin/users/alice/lock", method: .post, headers: bearer(adminToken))
            XCTAssertEqual(lock.status, .ok)
            let afterLock = try await client.execute(uri: "/v1/device/events?after=1&wait=1", method: .get, headers: bearer(phone.token))
            XCTAssertEqual(try decode(GerbangAPI.EventsResponse.self, afterLock.body).events.map(\.type), [.identityLocked])

            let audit = try await client.execute(uri: "/v1/admin/audit", method: .get, headers: bearer(adminToken))
            XCTAssertTrue(try decode(GerbangAPI.AuditResponse.self, audit.body).intact)
        }
    }

    func testErrorsAreJSONWithAStableCode() async throws {
        let service = try GerbangService(config: makeConfig())
        try await makeApp(service).test(.router) { client in
            let noToken = try await client.execute(uri: "/v1/admin/devices", method: .get)
            XCTAssertEqual(noToken.status.code, 401)
            XCTAssertEqual(try decode(GerbangAPI.ErrorBody.self, noToken.body).error, "unauthorized")

            let deviceTokenAsAdmin = try await client.execute(uri: "/v1/admin/devices", method: .get, headers: bearer("x"))
            XCTAssertEqual(deviceTokenAsAdmin.status.code, 401)

            let junk = try await client.execute(uri: "/v1/enroll", method: .post, headers: [.contentType: "application/json"],
                                                body: ByteBuffer(string: "{not json"))
            XCTAssertEqual(junk.status.code, 400)

            let unknown = try await client.execute(uri: "/v1/enroll", method: .post, headers: [.contentType: "application/json"],
                                                   body: try body(GerbangAPI.EnrollRequest(code: "AAAA-AAAA", publicKey: TestPhone().publicKeyBase64,
                                                                                           deviceName: "x", platform: "iOS")))
            XCTAssertEqual(unknown.status.code, 404)
            XCTAssertEqual(try decode(GerbangAPI.ErrorBody.self, unknown.body).error, "setup_code_unknown")
        }
    }

    func testLongPollWaitsForTheNextEvent() async throws {
        let service = try GerbangService(config: makeConfig())
        let phone = try await enrollPhone(service)
        try await makeApp(service).test(.router) { client in
            async let poll = client.execute(uri: "/v1/device/events?after=0&wait=5", method: .get, headers: bearer(phone.token))
            try await Task.sleep(nanoseconds: 700_000_000)
            try await service.signOut(user: "alice@example.com")
            let response = try await poll
            XCTAssertEqual(try decode(GerbangAPI.EventsResponse.self, response.body).events.map(\.type), [.sessionRevoked])
        }
    }
}
