import XCTest
@testable import GerbangTrustCore

final class WireProtocolTests: XCTestCase {
    func testRevocationEventsMapToSessionGuardEvents() {
        var guardian = SessionGuard(initialPolicy: .strict)
        let lock = GerbangAPI.DeviceEvent(sequence: 3, type: .identityLocked, issuedAt: 1_800_000_000)
        XCTAssertEqual(guardian.apply(lock.revocation!), .terminate(wipe: true, reason: .accountLocked))
        // A replayed older unlock can't undo the lock.
        let staleUnlock = GerbangAPI.DeviceEvent(sequence: 2, type: .identityUnlocked, issuedAt: 1_800_000_000)
        XCTAssertEqual(guardian.apply(staleUnlock.revocation!), .keep)
        XCTAssertEqual(guardian.identity, .locked)
    }

    func testApprovalPushNeverCarriesTheAnswer() throws {
        let push = GerbangAPI.ApprovalPush(id: "a1", application: "Mail", location: "Tokyo",
                                           createdAt: 1_800_000_000, lifetimeSeconds: 60, options: [12, 47, 83])
        let event = GerbangAPI.DeviceEvent(sequence: 1, type: .approvalRequested, issuedAt: 1_800_000_000, approval: push)
        let json = String(decoding: try JSONEncoder().encode(event), as: UTF8.self)
        XCTAssertFalse(json.contains("number"))
        XCTAssertEqual(event.approvalRequest?.options, [12, 47, 83])
        XCTAssertNil(GerbangAPI.DeviceEvent(sequence: 2, type: .policyChanged, issuedAt: 0).approvalRequest)
    }

    func testAnswerSignsTheSameBytesAsSignedApproval() {
        let signed = SignedApproval(requestID: "a1", chosenNumber: 47,
                                    decidedAt: Date(timeIntervalSince1970: 1_800_000_000.7),
                                    approved: true, signature: Data([1, 2, 3]))
        let answer = GerbangAPI.ApprovalAnswer(signed)
        XCTAssertEqual(answer.signedMessage(requestID: "a1"), signed.message)
        XCTAssertEqual(answer.signature, "AQID")
    }

    func testEveryRevocationTypeHasASharedSignalsName() {
        for type in GerbangAPI.EventType.allCases where GerbangAPI.DeviceEvent(sequence: 1, type: type, issuedAt: 0).revocation != nil {
            XCTAssertNotNil(type.sharedSignalsType, "\(type)")
        }
    }

    func testSignedAnswerAndRenewalUseTheDeviceKey() throws {
        struct EchoSigner: ApprovalSigner {
            func sign(_ message: Data) throws -> Data { Data("sig:".utf8) + message }
            var publicKey: Data { Data() }
        }
        let date = Date(timeIntervalSince1970: 1_800_000_000.9)
        let yes = try GerbangAPI.ApprovalAnswer.signed(requestID: "a1", chosenNumber: 47, at: date, signer: EchoSigner())
        XCTAssertEqual(Data(base64Encoded: yes.signature), Data("sig:v1|a1|47|1800000000|A".utf8))
        let no = try GerbangAPI.ApprovalAnswer.signed(requestID: "a1", chosenNumber: nil, at: date, signer: EchoSigner())
        XCTAssertEqual(Data(base64Encoded: no.signature), Data("sig:v1|a1|0|1800000000|D".utf8))
        let renew = try GerbangAPI.RenewRequest.signed(deviceID: "d1", at: date, signer: EchoSigner())
        XCTAssertEqual(Data(base64Encoded: renew.signature), Data("sig:v1|renew|d1|1800000000".utf8))
    }
}
