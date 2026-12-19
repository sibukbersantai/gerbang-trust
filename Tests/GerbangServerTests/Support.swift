import XCTest
import Crypto
import Foundation
import GerbangTrustCore
@testable import GerbangServer

final class TestClock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

/// A phone, as the server sees it: a P-256 key and the token it got at enrolment.
struct TestPhone {
    let key = P256.Signing.PrivateKey()
    var deviceID = ""
    var token = ""

    var publicKeyBase64: String { key.publicKey.x963Representation.base64EncodedString() }

    func answer(_ approvalID: String, number: Int, approved: Bool = true, at date: Date) throws -> GerbangAPI.ApprovalAnswer {
        let decided = Int64(date.timeIntervalSince1970)
        let message = SignedApproval.message(requestID: approvalID, chosenNumber: number,
                                             decidedAt: Date(timeIntervalSince1970: TimeInterval(decided)), approved: approved)
        let signature = try key.signature(for: message).derRepresentation
        return .init(chosenNumber: number, approved: approved, decidedAt: decided, signature: signature.base64EncodedString())
    }
}

extension TestPhone {
    func renewal(at date: Date) throws -> GerbangAPI.RenewRequest {
        let at = Int64(date.timeIntervalSince1970)
        let signature = try key.signature(for: GerbangAPI.RenewRequest.message(deviceID: deviceID, at: at)).derRepresentation
        return .init(at: at, signature: signature.base64EncodedString())
    }
}

let adminToken = "admin-token-0123456789-abcdef"

func makeConfig(file: URL? = nil) -> ServerConfig {
    ServerConfig(organisation: "gerbang.example.com", adminToken: adminToken, dataFile: file)
}

func enrollPhone(_ service: GerbangService, user: String = "alice@example.com", name: String = "Alice's iPhone") async throws -> TestPhone {
    var phone = TestPhone()
    let code = try await service.createSetupCode(.init(user: user))
    let response = try await service.enroll(.init(code: code.code, publicKey: phone.publicKeyBase64,
                                                  deviceName: name, platform: "iOS 18.2"))
    phone.deviceID = response.deviceID
    phone.token = response.deviceToken
    return phone
}

func expectError<T>(_ expected: ServiceError, _ work: () async throws -> T,
                    file: StaticString = #filePath, line: UInt = #line) async {
    do {
        _ = try await work()
        XCTFail("Expected \(expected.code)", file: file, line: line)
    } catch let error as ServiceError {
        XCTAssertEqual(error.code, expected.code, file: file, line: line)
    } catch {
        XCTFail("Unexpected \(error)", file: file, line: line)
    }
}

