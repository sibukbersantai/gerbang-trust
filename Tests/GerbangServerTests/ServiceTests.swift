import Foundation
import GerbangTrustCore
import XCTest
@testable import GerbangServer

final class EnrollmentServiceTests: XCTestCase {
    func testSetupCodeEnrolsOnceAndGivesThePolicy() async throws {
        let service = try GerbangService(config: makeConfig())
        let code = try await service.createSetupCode(.init(user: " Alice@Example.com "))
        XCTAssertTrue(code.code.range(of: #"^[0-9A-Z]{4}-[0-9A-Z]{4}$"#, options: .regularExpression) != nil)
        XCTAssertTrue(code.link.hasPrefix("gerbang://enroll?v=1&org=gerbang.example.com&code="))

        // The phone's own parser accepts the link the server makes.
        let parsed = EnrollmentParser.parse(code.link, defaultOrganisation: nil, now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(try parsed.get().organisation, "gerbang.example.com")
        let universal = EnrollmentParser.parse(code.universalLink, defaultOrganisation: nil, now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(try universal.get().code, try parsed.get().code)

        let phone = TestPhone()
        // Typed in lower case without the dash still works.
        let typed = code.code.lowercased().replacingOccurrences(of: "-", with: "")
        let enrolled = try await service.enroll(.init(code: typed, publicKey: phone.publicKeyBase64,
                                                      deviceName: "iPhone", platform: "iOS"))
        XCTAssertEqual(enrolled.user, "alice@example.com")
        XCTAssertEqual(enrolled.policy.organisation, "gerbang.example.com")
        XCTAssertGreaterThanOrEqual(enrolled.deviceToken.count, 43)

        await expectError(.setupCodeUsed) {
            try await service.enroll(.init(code: code.code, publicKey: phone.publicKeyBase64, deviceName: "x", platform: "iOS"))
        }
    }

    func testExpiredUnknownAndBadKeyAreRefused() async throws {
        let clock = TestClock()
        let service = try GerbangService(config: makeConfig(), now: { clock.now })
        let code = try await service.createSetupCode(.init(user: "bob", validForSeconds: 600))
        await expectError(.badPublicKey) {
            try await service.enroll(.init(code: code.code, publicKey: "bm90IGEga2V5", deviceName: "x", platform: "iOS"))
        }
        await expectError(.setupCodeUnknown) {
            try await service.enroll(.init(code: "AAAA-AAAA", publicKey: TestPhone().publicKeyBase64, deviceName: "x", platform: "iOS"))
        }
        clock.advance(601)
        await expectError(.setupCodeExpired) {
            try await service.enroll(.init(code: code.code, publicKey: TestPhone().publicKeyBase64, deviceName: "x", platform: "iOS"))
        }
    }

    func testTokensIdentifyDevices() async throws {
        let service = try GerbangService(config: makeConfig())
        let phone = try await enrollPhone(service)
        let id = try await service.device(forToken: phone.token)
        XCTAssertEqual(id, phone.deviceID)
        await expectError(.unauthorized) { try await service.device(forToken: "nope") }
        await expectError(.unauthorized) { try await service.device(forToken: nil) }
        let admin = await service.isAdmin(adminToken)
        let notAdmin = await service.isAdmin(phone.token)
        XCTAssertTrue(admin)
        XCTAssertFalse(notAdmin)
    }
}

final class ApprovalServiceTests: XCTestCase {
    func testRightNumberApprovesAndThePhoneNeverSeesIt() async throws {
        let clock = TestClock()
        let service = try GerbangService(config: makeConfig(), now: { clock.now })
        let phone = try await enrollPhone(service)
        let tablet = try await enrollPhone(service, name: "Alice's iPad")

        let request = try await service.requestApproval(.init(user: "alice@example.com", application: "Mail", location: "Tokyo"))
        XCTAssertEqual(request.status, .pending)
        let number = try XCTUnwrap(request.numberToShow)

        let events = try await service.events(forDevice: phone.deviceID, after: 0)
        let push = try XCTUnwrap(events.last?.approval)
        XCTAssertEqual(push.options.count, 3)
        XCTAssertTrue(push.options.contains(number))

        clock.advance(5)
        let answer = try phone.answer(request.id, number: number, at: clock.now)
        let result = try await service.answer(approval: request.id, fromDevice: phone.deviceID, answer)
        XCTAssertEqual(result.status, .approved)
        let status = try await service.approvalStatus(request.id)
        XCTAssertEqual(status.status, .approved)

        // The other device is told to close its prompt.
        let tabletEvents = try await service.events(forDevice: tablet.deviceID, after: 1)
        XCTAssertEqual(tabletEvents.map(\.type), [.approvalResolved])
        XCTAssertEqual(tabletEvents.first?.approvalID, request.id)

        // An answer can't be replayed.
        await expectError(.approvalClosed) {
            try await service.answer(approval: request.id, fromDevice: phone.deviceID, answer)
        }
    }

    func testWrongNumberDenialAndExpiry() async throws {
        let clock = TestClock()
        let service = try GerbangService(config: makeConfig(), now: { clock.now })
        let phone = try await enrollPhone(service)

        let first = try await service.requestApproval(.init(user: "alice@example.com", application: "Mail"))
        let wrong = first.numberToShow! == 10 ? 11 : 10
        let r1 = try await service.answer(approval: first.id, fromDevice: phone.deviceID,
                                          try phone.answer(first.id, number: wrong, at: clock.now))
        XCTAssertEqual(r1.status, .wrongNumber)

        let second = try await service.requestApproval(.init(user: "alice@example.com", application: "Mail"))
        let r2 = try await service.answer(approval: second.id, fromDevice: phone.deviceID,
                                          try phone.answer(second.id, number: 0, approved: false, at: clock.now))
        XCTAssertEqual(r2.status, .denied)

        let third = try await service.requestApproval(.init(user: "alice@example.com", application: "Mail"))
        clock.advance(61)
        let expired = try await service.approvalStatus(third.id)
        XCTAssertEqual(expired.status, .expired)
        await expectError(.approvalClosed) {
            try await service.answer(approval: third.id, fromDevice: phone.deviceID,
                                     try phone.answer(third.id, number: third.numberToShow!, at: clock.now))
        }
    }

    func testForgedOrOtherPeoplesAnswersAreRefused() async throws {
        let clock = TestClock()
        let service = try GerbangService(config: makeConfig(), now: { clock.now })
        let alice = try await enrollPhone(service)
        let mallory = try await enrollPhone(service, user: "mallory@example.com")
        let request = try await service.requestApproval(.init(user: "alice@example.com", application: "Mail"))
        let number = request.numberToShow!

        // Signed by a key the server never registered for this device.
        var forged = try TestPhone().answer(request.id, number: number, at: clock.now)
        await expectError(.badSignature) {
            try await service.answer(approval: request.id, fromDevice: alice.deviceID, forged)
        }
        // Signed for a different time than it claims.
        forged = try alice.answer(request.id, number: number, at: clock.now)
        forged.decidedAt += 1
        await expectError(.badSignature) {
            try await service.answer(approval: request.id, fromDevice: alice.deviceID, forged)
        }
        // Another person's phone.
        await expectError(.approvalNotForDevice) {
            try await service.answer(approval: request.id, fromDevice: mallory.deviceID,
                                     try mallory.answer(request.id, number: number, at: clock.now))
        }
        // A phone with the wrong clock.
        await expectError(.clockSkew) {
            try await service.answer(approval: request.id, fromDevice: alice.deviceID,
                                     try alice.answer(request.id, number: number, at: clock.now.addingTimeInterval(-600)))
        }
        let status = try await service.approvalStatus(request.id)
        XCTAssertEqual(status.status, .pending)
    }

    func testPushBombingIsBlockedOnTheFourthRequest() async throws {
        let clock = TestClock()
        let service = try GerbangService(config: makeConfig(), now: { clock.now })
        _ = try await enrollPhone(service)
        for _ in 0..<3 {
            let ok = try await service.requestApproval(.init(user: "alice@example.com", application: "VPN"))
            XCTAssertEqual(ok.status, .pending)
            clock.advance(10)
        }
        let blocked = try await service.requestApproval(.init(user: "alice@example.com", application: "VPN"))
        XCTAssertEqual(blocked.status, .blockedTooManyRequests)
        XCTAssertNil(blocked.numberToShow)
        clock.advance(5 * 60)
        let later = try await service.requestApproval(.init(user: "alice@example.com", application: "VPN"))
        XCTAssertEqual(later.status, .pending)
    }

    func testNoDeviceMeansNoRequest() async throws {
        let service = try GerbangService(config: makeConfig())
        await expectError(.noDevice) {
            try await service.requestApproval(.init(user: "nobody", application: "Mail"))
        }
    }
}

final class KillSwitchServiceTests: XCTestCase {
    func testLockingAnAccountReachesThePhoneAndStopsEverything() async throws {
        let service = try GerbangService(config: makeConfig())
        let phone = try await enrollPhone(service)
        let pending = try await service.requestApproval(.init(user: "alice@example.com", application: "Mail"))

        try await service.lock(user: "ALICE@example.com")

        let events = try await service.events(forDevice: phone.deviceID, after: 1)
        XCTAssertEqual(events.map(\.type), [.identityLocked])
        var guardian = SessionGuard(initialPolicy: .strict)
        XCTAssertEqual(guardian.apply(events[0].revocation!), .terminate(wipe: true, reason: .accountLocked))

        let closed = try await service.approvalStatus(pending.id)
        XCTAssertEqual(closed.status, .blockedAccountLocked)
        let blocked = try await service.requestApproval(.init(user: "alice@example.com", application: "Mail"))
        XCTAssertEqual(blocked.status, .blockedAccountLocked)
        await expectError(.accountLocked) { try await service.policy(forDevice: phone.deviceID) }
        await expectError(.accountLocked) {
            let code = try await service.createSetupCode(.init(user: "alice@example.com"))
            return try await service.enroll(.init(code: code.code, publicKey: TestPhone().publicKeyBase64,
                                                  deviceName: "new", platform: "iOS"))
        }

        try await service.unlock(user: "alice@example.com")
        let after = try await service.events(forDevice: phone.deviceID, after: 2)
        XCTAssertEqual(after.map(\.type), [.identityUnlocked])
        _ = try await service.policy(forDevice: phone.deviceID)
    }

    func testRevokedDeviceLearnsItAndCanDoNothingElse() async throws {
        let service = try GerbangService(config: makeConfig())
        let phone = try await enrollPhone(service)
        let other = try await enrollPhone(service, name: "Second phone")
        try await service.revoke(device: phone.deviceID)

        // The token still opens the event feed, so the phone can wipe itself.
        let id = try await service.device(forToken: phone.token)
        let events = try await service.events(forDevice: id, after: 0)
        XCTAssertEqual(events.last?.type, .deviceRevoked)
        await expectError(.deviceRevoked) { try await service.policy(forDevice: id) }

        // New sign-in requests only go to the devices that are left.
        let request = try await service.requestApproval(.init(user: "alice@example.com", application: "Mail"))
        let revokedEvents = try await service.events(forDevice: phone.deviceID, after: 1)
        XCTAssertTrue(revokedEvents.isEmpty)
        let otherEvents = try await service.events(forDevice: other.deviceID, after: 0)
        XCTAssertEqual(otherEvents.last?.approval?.id, request.id)
        let devices = await service.deviceList()
        XCTAssertEqual(devices.filter(\.revoked).map(\.id), [phone.deviceID])
    }

    func testSignOutEndsSessionsWithoutWiping() async throws {
        let service = try GerbangService(config: makeConfig())
        let phone = try await enrollPhone(service)
        try await service.signOut(user: "alice@example.com")
        let event = try await service.events(forDevice: phone.deviceID, after: 0).last!
        var guardian = SessionGuard(initialPolicy: .strict)
        XCTAssertEqual(guardian.apply(event.revocation!), .terminate(wipe: false, reason: .signedOutRemotely))
    }

    func testDeviceAccessEnds() async throws {
        let clock = TestClock()
        var config = makeConfig()
        config.deviceLifetime = 3600
        let service = try GerbangService(config: config, now: { clock.now })
        let phone = try await enrollPhone(service)
        clock.advance(3601)
        await expectError(.deviceExpired) { try await service.device(forToken: phone.token) }
        await expectError(.noDevice) {
            try await service.requestApproval(.init(user: "alice@example.com", application: "Mail"))
        }
    }
}

final class RenewalServiceTests: XCTestCase {
    func testOnlyTheDeviceKeyCanRenew() async throws {
        let clock = TestClock()
        var config = makeConfig()
        config.deviceLifetime = 3600
        let service = try GerbangService(config: config, now: { clock.now })
        var phone = try await enrollPhone(service)
        clock.advance(3000)
        var stolen = TestPhone()
        stolen.deviceID = phone.deviceID
        await expectError(.badSignature) { try await service.renew(device: phone.deviceID, try stolen.renewal(at: clock.now)) }
        let renewed = try await service.renew(device: phone.deviceID, try phone.renewal(at: clock.now))
        XCTAssertEqual(renewed.expiresAt, Int64(clock.now.timeIntervalSince1970) + 3600)
        clock.advance(1000)
        _ = try await service.device(forToken: phone.token)
        phone.token = ""
    }
}

final class PolicyAndStorageTests: XCTestCase {
    func testPolicyUpdateIsCheckedAndPushed() async throws {
        let service = try GerbangService(config: makeConfig())
        let phone = try await enrollPhone(service)
        var policy = await service.currentPolicy()
        policy.rules[0].minimumTrust = "very trusted"
        await expectError(.invalid("policy", "")) { try await service.setPolicy(policy) }

        policy = await service.currentPolicy()
        policy.organisation = "someone-else.example"
        policy.appLock.graceSeconds = 30
        try await service.setPolicy(policy)
        let saved = try await service.policy(forDevice: phone.deviceID)
        XCTAssertEqual(saved.appLock.graceSeconds, 30)
        XCTAssertEqual(saved.organisation, "gerbang.example.com")
        let events = try await service.events(forDevice: phone.deviceID, after: 0)
        XCTAssertEqual(events.last?.type, .policyChanged)
    }

    func testStateSurvivesARestartAndAnEditedLogStopsStartup() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = dir.appendingPathComponent("state.json")
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = try GerbangService(config: makeConfig(file: file))
        let phone = try await enrollPhone(first)
        try await first.lock(user: "alice@example.com")

        let second = try GerbangService(config: makeConfig(file: file))
        let id = try await second.device(forToken: phone.token)
        XCTAssertEqual(id, phone.deviceID)
        await expectError(.accountLocked) { try await second.policy(forDevice: id) }
        let audit = await second.auditTrail()
        XCTAssertTrue(audit.intact)
        XCTAssertEqual(audit.entries.map(\.event).last, "account alice@example.com locked")
        XCTAssertFalse(audit.entries.contains { $0.event.contains(phone.token) })

        // Someone deletes the "locked" line from the file.
        var json = try String(contentsOf: file, encoding: .utf8)
        json = json.replacingOccurrences(of: "account alice@example.com locked", with: "nothing happened")
        try json.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try GerbangService(config: makeConfig(file: file)))
    }

    func testConfigFromEnvironment() throws {
        XCTAssertThrowsError(try ServerConfig.fromEnvironment([:])) {
            XCTAssertEqual($0 as? ServerConfig.Problem, .missing("GERBANG_ORGANISATION"))
        }
        XCTAssertThrowsError(try ServerConfig.fromEnvironment(["GERBANG_ORGANISATION": "https://x.example",
                                                               "GERBANG_ADMIN_TOKEN": adminToken]))
        XCTAssertThrowsError(try ServerConfig.fromEnvironment(["GERBANG_ORGANISATION": "x.example",
                                                               "GERBANG_ADMIN_TOKEN": "short"]))
        let config = try ServerConfig.fromEnvironment(["GERBANG_ORGANISATION": "Gerbang.Example.com",
                                                       "GERBANG_ADMIN_TOKEN": adminToken,
                                                       "GERBANG_PORT": "9000", "GERBANG_DEVICE_DAYS": "30"])
        XCTAssertEqual(config.organisation, "gerbang.example.com")
        XCTAssertEqual(config.port, 9000)
        XCTAssertEqual(config.deviceLifetime, 30 * 24 * 3600)
    }
}
