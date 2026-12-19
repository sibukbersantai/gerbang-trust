import Foundation
import GerbangTrustCore

/// The server's rules, with no HTTP in sight, so every rule is unit-tested directly.
/// An actor: one change at a time, and each change is saved before it is answered.
public actor GerbangService {
    public typealias Clock = @Sendable () -> Date

    let config: ServerConfig
    private var state: ServerState
    private var audit: AuditLog
    private let file: StateFile
    private let now: Clock
    /// Push-bombing guard per person. Kept in memory: a restart resets the window, which is fine.
    private var fatigue: [String: PromptFatigueGuard] = [:]
    /// Events kept per device for phones that were offline.
    private let eventBacklog = 200

    public init(config: ServerConfig, now: @escaping Clock = { Date() }) throws {
        self.config = config
        self.now = now
        file = StateFile(url: config.dataFile)
        if let saved = try file.load() {
            state = saved
            // Refuse to start on an edited log, so tampering can't go unnoticed.
            audit = try AuditLog(restoring: saved.audit, hash: Secrets.auditHash)
        } else {
            var policy = PolicyDocument.sample
            policy.organisation = config.organisation
            state = ServerState(policy: policy)
            audit = AuditLog(hash: Secrets.auditHash)
        }
    }

    // MARK: Tokens

    public func isAdmin(_ token: String?) -> Bool {
        guard let token else { return false }
        return Secrets.constantTimeEqual(token, config.adminToken)
    }

    public func canRequestApprovals(_ token: String?) -> Bool {
        guard let token else { return false }
        if let integration = config.integrationToken, Secrets.constantTimeEqual(token, integration) { return true }
        return isAdmin(token)
    }

    /// Finds the device for a bearer token. Revoked devices still authenticate,
    /// so they can collect the event that tells them to wipe; other calls refuse them.
    public func device(forToken token: String?) throws -> String {
        guard let token, !token.isEmpty else { throw ServiceError.unauthorized }
        let hash = Secrets.sha256(Data(token.utf8))
        guard let device = state.devices.values.first(where: { $0.tokenHash == hash }) else {
            throw ServiceError.unauthorized
        }
        if !device.revoked, device.expiresAt <= now() { throw ServiceError.deviceExpired }
        state.devices[device.id]?.lastSeenAt = now()
        return device.id
    }

    // MARK: Enrolment

    public func createSetupCode(_ request: GerbangAPI.SetupCodeRequest) throws -> GerbangAPI.SetupCodeResponse {
        let user = try normaliseUser(request.user)
        let lifetime = TimeInterval(request.validForSeconds ?? Int(config.setupCodeLifetime))
        guard (60...(30 * 24 * 3600)).contains(lifetime) else {
            throw ServiceError.invalid("valid_for_seconds", "Use 60 seconds to 30 days.")
        }
        var code = Secrets.setupCode()
        while state.setupCodes[code] != nil { code = Secrets.setupCode() }
        let created = now()
        let expires = created.addingTimeInterval(lifetime)
        state.setupCodes[code] = .init(user: user, createdAt: created, expiresAt: expires, usedAt: nil)
        log("setup code issued for \(user)")
        try save()

        let exp = Int64(expires.timeIntervalSince1970)
        let org = config.organisation
        return GerbangAPI.SetupCodeResponse(
            code: "\(code.prefix(4))-\(code.suffix(4))",
            expiresAt: exp,
            link: "gerbang://enroll?v=1&org=\(org)&code=\(code)&exp=\(exp)",
            universalLink: "https://\(org)/.well-known/gerbang/enroll?v=1&code=\(code)&exp=\(exp)"
        )
    }

    public func enroll(_ request: GerbangAPI.EnrollRequest) throws -> GerbangAPI.EnrollResponse {
        guard let code = EnrollmentParser.normaliseCode(request.code) else { throw ServiceError.setupCodeUnknown }
        guard let setup = state.setupCodes[code] else { throw ServiceError.setupCodeUnknown }
        guard setup.usedAt == nil else { throw ServiceError.setupCodeUsed }
        guard setup.expiresAt > now() else { throw ServiceError.setupCodeExpired }
        guard let key = Data(base64Encoded: request.publicKey), Secrets.isValidPublicKey(key) else {
            throw ServiceError.badPublicKey
        }
        guard !state.lockedUsers.contains(setup.user) else { throw ServiceError.accountLocked }
        let name = String(request.deviceName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        let platform = String(request.platform.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))

        let token = Secrets.token()
        let id = UUID().uuidString.lowercased()
        let enrolled = now()
        state.setupCodes[code]?.usedAt = enrolled
        state.devices[id] = .init(id: id, user: setup.user, name: name.isEmpty ? "Unnamed device" : name,
                                  platform: platform.isEmpty ? "unknown" : platform,
                                  publicKey: key, tokenHash: Secrets.sha256(Data(token.utf8)),
                                  enrolledAt: enrolled, expiresAt: enrolled.addingTimeInterval(config.deviceLifetime),
                                  lastSeenAt: enrolled, revoked: false, lastSequence: 0, events: [])
        log("device \(id) enrolled for \(setup.user)")
        try save()
        return GerbangAPI.EnrollResponse(deviceID: id, deviceToken: token, organisation: config.organisation,
                                         user: setup.user,
                                         expiresAt: Int64(enrolled.addingTimeInterval(config.deviceLifetime).timeIntervalSince1970),
                                         policy: state.policy)
    }

    // MARK: Device calls

    public func policy(forDevice id: String) throws -> PolicyDocument {
        try activeDevice(id)
        return state.policy
    }

    /// Events after `cursor`. Works for revoked devices too, so they learn they were revoked.
    public func events(forDevice id: String, after cursor: UInt64) throws -> [GerbangAPI.DeviceEvent] {
        guard let device = state.devices[id] else { throw ServiceError.deviceUnknown }
        return device.events.filter { $0.sequence > cursor }
    }

    /// Extends a device's access by the configured lifetime. The device must prove it still
    /// holds its key, so a copied token can't keep itself alive.
    public func renew(device id: String, _ request: GerbangAPI.RenewRequest) throws -> GerbangAPI.RenewResponse {
        let device = try activeDevice(id)
        let at = Date(timeIntervalSince1970: TimeInterval(request.at))
        guard abs(at.timeIntervalSince(now())) <= 300 else { throw ServiceError.clockSkew }
        guard let signature = Data(base64Encoded: request.signature),
              Secrets.verify(signature: signature, message: GerbangAPI.RenewRequest.message(deviceID: id, at: request.at),
                             publicKey: device.publicKey) else { throw ServiceError.badSignature }
        let expires = now().addingTimeInterval(config.deviceLifetime)
        state.devices[id]?.expiresAt = expires
        log("device \(id) of \(device.user) renewed")
        try save()
        return .init(expiresAt: Int64(expires.timeIntervalSince1970))
    }

    public func answer(approval approvalID: String, fromDevice deviceID: String,
                       _ answer: GerbangAPI.ApprovalAnswer) throws -> GerbangAPI.ApprovalStatusResponse {
        let device = try activeDevice(deviceID)
        guard var approval = state.approvals[approvalID] else { throw ServiceError.approvalUnknown }
        guard approval.user == device.user else { throw ServiceError.approvalNotForDevice }
        expireIfNeeded(&approval)
        guard approval.status == .pending else {
            state.approvals[approvalID] = approval
            throw ServiceError.approvalClosed
        }
        let decidedAt = Date(timeIntervalSince1970: TimeInterval(answer.decidedAt))
        guard abs(decidedAt.timeIntervalSince(now())) <= 300 else { throw ServiceError.clockSkew }
        guard let signature = Data(base64Encoded: answer.signature),
              Secrets.verify(signature: signature, message: answer.signedMessage(requestID: approvalID),
                             publicKey: device.publicKey) else {
            log("rejected unsigned answer for sign-in \(approvalID) from device \(deviceID)")
            try save()
            throw ServiceError.badSignature
        }

        // The phone never knew the right number; the check happens here.
        let status: GerbangAPI.ApprovalStatus
        if !answer.approved { status = .denied }
        else if answer.chosenNumber == approval.number { status = .approved }
        else { status = .wrongNumber }
        approval.status = status
        approval.decidedByDevice = deviceID
        state.approvals[approvalID] = approval
        log("sign-in \(approvalID) for \(approval.user) to \(approval.application): \(status.rawValue) on device \(deviceID)")
        for other in devices(of: approval.user) where other != deviceID {
            emit(.approvalResolved, to: other, approvalID: approvalID)
        }
        try save()
        return .init(id: approvalID, status: status, decidedByDevice: deviceID)
    }

    // MARK: Sign-in approvals (integration side)

    public func requestApproval(_ request: GerbangAPI.ApprovalCreateRequest) throws -> GerbangAPI.ApprovalCreateResponse {
        let user = try normaliseUser(request.user)
        let application = request.application.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !application.isEmpty, application.count <= 80 else {
            throw ServiceError.invalid("application", "Name the app being signed in to, in 1 to 80 characters.")
        }
        let created = now()
        let id = UUID().uuidString.lowercased()
        let expires = created.addingTimeInterval(config.approvalLifetime)
        func blocked(_ status: GerbangAPI.ApprovalStatus) throws -> GerbangAPI.ApprovalCreateResponse {
            state.approvals[id] = .init(id: id, user: user, application: application, location: request.location,
                                        createdAt: created, expiresAt: expires, number: 0, options: [],
                                        status: status, decidedByDevice: nil)
            log("sign-in \(id) for \(user) to \(application): \(status.rawValue)")
            try save()
            return .init(id: id, status: status, numberToShow: nil, expiresAt: Int64(expires.timeIntervalSince1970))
        }

        if state.lockedUsers.contains(user) { return try blocked(.blockedAccountLocked) }
        let targets = devices(of: user)
        guard !targets.isEmpty else { throw ServiceError.noDevice }
        var guardian = fatigue[user] ?? PromptFatigueGuard()
        let admitted = guardian.admit(at: created)
        fatigue[user] = guardian
        if !admitted { return try blocked(.blockedTooManyRequests) }

        var rng = SystemRandomNumberGenerator()
        let challenge = NumberMatch.makeChallenge(using: &rng)
        state.approvals[id] = .init(id: id, user: user, application: application, location: request.location,
                                    createdAt: created, expiresAt: expires, number: challenge.number,
                                    options: challenge.options, status: .pending, decidedByDevice: nil)
        let push = GerbangAPI.ApprovalPush(id: id, application: application, location: request.location,
                                           createdAt: Int64(created.timeIntervalSince1970),
                                           lifetimeSeconds: Int(config.approvalLifetime), options: challenge.options)
        for device in targets { emit(.approvalRequested, to: device, approval: push) }
        log("sign-in \(id) for \(user) to \(application): asked on \(targets.count) device(s)")
        try save()
        return .init(id: id, status: .pending, numberToShow: challenge.number, expiresAt: Int64(expires.timeIntervalSince1970))
    }

    public func approvalStatus(_ id: String) throws -> GerbangAPI.ApprovalStatusResponse {
        guard var approval = state.approvals[id] else { throw ServiceError.approvalUnknown }
        expireIfNeeded(&approval)
        state.approvals[id] = approval
        return .init(id: id, status: approval.status, decidedByDevice: approval.decidedByDevice)
    }

    // MARK: Admin actions (the kill switch)

    public func lock(user raw: String) throws {
        let user = try normaliseUser(raw)
        state.lockedUsers.insert(user)
        for device in devices(of: user) { emit(.identityLocked, to: device) }
        for (id, var approval) in state.approvals where approval.user == user && approval.status == .pending {
            approval.status = .blockedAccountLocked
            state.approvals[id] = approval
        }
        log("account \(user) locked")
        try save()
    }

    public func unlock(user raw: String) throws {
        let user = try normaliseUser(raw)
        state.lockedUsers.remove(user)
        for device in devices(of: user) { emit(.identityUnlocked, to: device) }
        log("account \(user) unlocked")
        try save()
    }

    public func signOut(user raw: String) throws {
        let user = try normaliseUser(raw)
        for device in devices(of: user) { emit(.sessionRevoked, to: device) }
        log("account \(user) signed out on all devices")
        try save()
    }

    public func revoke(device id: String) throws {
        guard let device = state.devices[id] else { throw ServiceError.deviceUnknown }
        guard !device.revoked else { return }
        state.devices[id]?.revoked = true
        emit(.deviceRevoked, to: id)
        log("device \(id) of \(device.user) revoked")
        try save()
    }

    public func setPolicy(_ policy: PolicyDocument) throws {
        if case .failure(let problem) = policy.compile() {
            throw ServiceError.invalid("policy", "The policy has a problem: \(problem).")
        }
        var next = policy
        next.organisation = config.organisation
        state.policy = next
        for device in state.devices.values where !device.revoked { emit(.policyChanged, to: device.id) }
        log("policy updated")
        try save()
    }

    public func currentPolicy() -> PolicyDocument { state.policy }

    public func deviceList() -> [GerbangAPI.DeviceSummary] {
        state.devices.values.sorted { $0.enrolledAt < $1.enrolledAt }.map {
            .init(id: $0.id, user: $0.user, name: $0.name, platform: $0.platform,
                  enrolledAt: Int64($0.enrolledAt.timeIntervalSince1970),
                  expiresAt: Int64($0.expiresAt.timeIntervalSince1970),
                  lastSeenAt: $0.lastSeenAt.map { Int64($0.timeIntervalSince1970) }, revoked: $0.revoked)
        }
    }

    public func auditTrail() -> GerbangAPI.AuditResponse {
        let intact = AuditLog.firstBrokenEntry(in: audit.entries, hash: Secrets.auditHash) == nil
        return .init(intact: intact, entries: audit.entries.map {
            .init(index: $0.index, at: Int64($0.timestamp.timeIntervalSince1970), event: $0.event,
                  hash: $0.hash.map { String(format: "%02x", $0) }.joined())
        })
    }

    // MARK: Helpers

    @discardableResult
    private func activeDevice(_ id: String) throws -> ServerState.Device {
        guard let device = state.devices[id] else { throw ServiceError.deviceUnknown }
        guard !device.revoked else { throw ServiceError.deviceRevoked }
        guard device.expiresAt > now() else { throw ServiceError.deviceExpired }
        guard !state.lockedUsers.contains(device.user) else { throw ServiceError.accountLocked }
        return device
    }

    private func devices(of user: String) -> [String] {
        let time = now()
        return state.devices.values
            .filter { $0.user == user && !$0.revoked && $0.expiresAt > time }
            .sorted { $0.enrolledAt < $1.enrolledAt }
            .map(\.id)
    }

    private func emit(_ type: GerbangAPI.EventType, to deviceID: String,
                      approval: GerbangAPI.ApprovalPush? = nil, approvalID: String? = nil) {
        guard var device = state.devices[deviceID] else { return }
        device.lastSequence += 1
        device.events.append(.init(sequence: device.lastSequence, type: type,
                                   issuedAt: Int64(now().timeIntervalSince1970),
                                   approval: approval, approvalID: approvalID ?? approval?.id))
        if device.events.count > eventBacklog { device.events.removeFirst(device.events.count - eventBacklog) }
        state.devices[deviceID] = device
    }

    private func expireIfNeeded(_ approval: inout ServerState.Approval) {
        if approval.status == .pending, approval.expiresAt <= now() { approval.status = .expired }
    }

    private func normaliseUser(_ raw: String) throws -> String {
        let user = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !user.isEmpty, user.count <= 254 else {
            throw ServiceError.invalid("user", "Give the person's user name or email, up to 254 characters.")
        }
        return user
    }

    private func log(_ event: String) {
        audit.append(event, at: now())
        state.audit = audit.entries
    }

    private func save() throws { try file.save(state) }
}
