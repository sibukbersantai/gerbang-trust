import CryptoKit
import Foundation
import GerbangTrustCore
import LocalAuthentication
import Observation
import UIKit
import WebKit

@MainActor
@Observable
final class AppModel {
    // Policy (from MDM managed app configuration, or the bundled sample)
    private(set) var policy: PolicyDocument.Compiled
    private(set) var policyProblem: PolicyDocument.Problem?
    private(set) var policyIsManaged = false
    var engine: PolicyEngine { policy.engine }

    // Enrolment
    private(set) var enrollment: EnrollmentState
    private(set) var enrollmentError: EnrollmentError?

    // Posture
    private(set) var signals: PostureSignals
    private(set) var posture: PostureAssessment
    private(set) var lastStrongAuth: Date?

    // App lock
    private(set) var isLocked = false
    /// Face ID starts by itself on the lock screen (off only for the "locked" demo screenshot).
    let autoUnlock = ProcessInfo.processInfo.environment["GERBANG_DEMO"] != "locked"
    private var backgroundedAt: Date?

    // Session
    private(set) var session = SessionGuard(initialPolicy: .strict)
    private(set) var sessionID = UUID()          // a new ID gives the browser a fresh, empty data store
    private(set) var openURL: URL?
    private(set) var blocked: BlockExplanation?
    private(set) var notice: String?

    // Approvals
    private(set) var pendingApproval: ApprovalRequest?
    private(set) var lastOutcome: ApprovalOutcome?
    private var fatigue = PromptFatigueGuard()
    private(set) var signer: ApprovalSigner
    private(set) var usingHardwareKey: Bool
    /// False after a wipe: the old device key is gone and the user must enrol again.
    private(set) var keyEnrolled = true

    // Audit
    private(set) var audit = AuditLog(hash: { Data(SHA256.hash(data: $0)) })
    private var backend = DemoBackend()
    private var observers: [NSObjectProtocol] = []

    // Server (nil while the app runs as a self-contained demo)
    private(set) var serverLink: ServerLink?
    private var eventTask: Task<Void, Never>?
    /// True when nothing is connected to a real server: the demo sections show.
    var isDemo: Bool { serverLink == nil }

    init() {
        let (compiled, problem, managed) = AppModel.loadPolicy()
        policy = compiled
        policyProblem = problem
        policyIsManaged = managed
        enrollment = EnrollmentStore.load()
        let s = PostureCollector.collect()
        signals = s
        posture = PostureEvaluator.assess(s, baseline: compiled.baseline, now: Date())
        if SecureEnclaveSigner.isAvailable, let hw = try? SecureEnclaveSigner() {
            signer = hw
            usingHardwareKey = true
        } else {
            signer = SoftwareSigner()
            usingHardwareKey = false
        }
        isLocked = enrollment.isActive(now: Date()) && compiled.appLock.shouldLock(backgroundedAt: nil, now: Date())
        serverLink = ServerLink.load()
        log("app started, posture \(posture.level) score \(posture.score), policy \(managed ? "managed" : "sample")")
        watchDevice()
        if serverLink != nil {
            startEventLoop()
            Task { await refreshServerPolicy() }
        }
    }

    // MARK: Policy

    /// Reads `com.apple.configuration.managed` → `policy` (a JSON string or data) pushed by MDM.
    private static func loadPolicy() -> (PolicyDocument.Compiled, PolicyDocument.Problem?, Bool) {
        let managedDict = UserDefaults.standard.dictionary(forKey: "com.apple.configuration.managed")
        var data: Data?
        if let string = managedDict?["policy"] as? String { data = Data(string.utf8) }
        if let raw = managedDict?["policy"] as? Data { data = raw }
        // Order: MDM's policy, then the one the organisation's server sent, then the bundled sample.
        let serverPolicy = ServerLink.savedPolicy.flatMap { try? PolicyDocument.decode($0).get() }
        let (compiled, problem) = PolicyDocument.resolve(managed: data, fallback: serverPolicy ?? .sample)
        return (compiled, problem, (data != nil && problem == nil) || serverPolicy != nil)
    }

    private func reloadPolicy(force: Bool = false) {
        let (compiled, problem, managed) = AppModel.loadPolicy()
        guard force || managed != policyIsManaged || problem != policyProblem || compiled.organisation != policy.organisation else { return }
        policy = compiled
        policyProblem = problem
        policyIsManaged = managed
        log("policy reloaded (\(managed ? "managed" : "sample"))")
        refreshPosture(reason: "policy change")
    }

    // MARK: Enrolment

    func submitEnrollment(_ raw: String) {
        switch EnrollmentParser.parse(raw, defaultOrganisation: policy.organisation, now: Date()) {
        case .failure(let error):
            enrollmentError = error
            log("enrolment input rejected: \(error)")
        case .success(let payload):
            enrollmentError = nil
            setEnrollment(.pendingApproval(organisation: payload.organisation, requestedAt: Date()))
            log("enrolment requested for \(payload.organisation)")
            if !AppModel.isDemoOrganisation(payload.organisation) {
                Task { await enrollWithServer(payload) }
                return
            }
            Task {
                // Demo: the org's policy auto-approves after a short wait. In production this
                // is a push from the server, or an admin approving in the console.
                // UI tests wait a little longer so the waiting screen can be captured.
                let uiTest = ProcessInfo.processInfo.environment["GERBANG_UITEST"] == "1"
                try? await Task.sleep(for: .seconds(uiTest ? 5 : 2))
                approveEnrollmentForDemo(organisation: payload.organisation)
            }
        }
    }

    func clearEnrollmentError() { enrollmentError = nil }

    private func approveEnrollmentForDemo(organisation: String) {
        guard case .pendingApproval = enrollment else { return }
        let expiry = Date().addingTimeInterval(90 * 24 * 3600)
        setEnrollment(.enrolled(organisation: organisation, deviceID: UUID().uuidString, expiresAt: expiry))
        lastStrongAuth = Date()
        log("device enrolled with \(organisation)")
    }

    func renewEnrollment() async {
        guard case .enrolled(let org, let id, _) = enrollment else { return }
        guard await authenticate(reason: String(localized: "Renew access on this device")) else { return }
        if let link = serverLink {
            do {
                let signer = self.signer
                let request = try await Task.detached {
                    try GerbangAPI.RenewRequest.signed(deviceID: link.deviceID, at: Date(), signer: signer)
                }.value
                let reply = try await link.client.renew(request)
                setEnrollment(.enrolled(organisation: org, deviceID: id,
                                        expiresAt: Date(timeIntervalSince1970: TimeInterval(reply.expiresAt))))
                log("enrolment renewed with the server")
            } catch {
                notice = String(localized: "Couldn't renew access. Check your connection and try again.")
                log("renewal failed: \(error)")
            }
            return
        }
        setEnrollment(.enrolled(organisation: org, deviceID: id, expiresAt: Date().addingTimeInterval(90 * 24 * 3600)))
        log("enrolment renewed")
    }

    func resetEnrollment() {
        endServerLink()
        setEnrollment(.notEnrolled)
        closeBrowser()
    }

    private func setEnrollment(_ state: EnrollmentState) {
        enrollment = state
        EnrollmentStore.save(state)
    }

    // MARK: App lock and privacy

    func sceneDidEnterBackground() {
        backgroundedAt = Date()
        if policy.clearClipboardOnBackground, !currentPolicy.allowCopy, openURL != nil {
            UIPasteboard.general.items = []
            log("clipboard cleared on background")
        }
    }

    func sceneDidBecomeActive() {
        // Cold start is handled in init; here only a return from the background can lock.
        if let since = backgroundedAt, enrollment.isActive(now: Date()),
           policy.appLock.shouldLock(backgroundedAt: since, now: Date()) {
            isLocked = true
        }
        backgroundedAt = nil
        reloadPolicy()
        refreshPosture(reason: "app became active")
    }

    func unlock() async {
        if await authenticate(reason: String(localized: "Unlock to see your work sites")) {
            isLocked = false
            lastStrongAuth = Date()
            log("app unlocked")
        }
    }

    private func authenticate(reason: String) async -> Bool {
        #if DEBUG
        // UI tests can't answer the system Face ID / passcode sheet; GERBANG_UITEST stands in for a match.
        if ProcessInfo.processInfo.environment["GERBANG_UITEST"] == "1" {
            log("identity check simulated for UI test")
            return true
        }
        #endif
        let context = LAContext()
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            // The Simulator has no passcode by default; don't trap the demo behind it.
            #if targetEnvironment(simulator)
            return true
            #else
            return false
            #endif
        }
    }

    // MARK: Posture

    func refreshPosture(reason: String) {
        signals = PostureCollector.collect()
        posture = PostureEvaluator.assess(signals, baseline: policy.baseline, now: Date())
        log("posture \(posture.level) (\(posture.score)) after \(reason)")
        reevaluateOpenPage()
    }

    private func watchDevice() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPosture(reason: "screen capture change") }
        })
        observers.append(center.addObserver(forName: UIApplication.userDidTakeScreenshotNotification, object: nil, queue: .main) { [weak self] _ in
            // iOS can't block screenshots; we record them so admins can see it.
            MainActor.assumeIsolated { self?.log("screenshot taken while \(self?.openURL?.host ?? "no page") was open") }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadPolicy() }
        })
    }

    // MARK: Browsing

    var identity: IdentityState { session.deviceRevoked ? .revoked : session.identity }

    func decide(host: String) -> AccessDecision {
        let decision = engine.decide(context(for: host))
        log("\(host): \(decision)")
        return decision
    }

    var currentPolicy: ContentPolicy {
        guard let host = openURL?.host,
              case .allow(let policy) = engine.decide(context(for: host)) else { return .strict }
        return policy
    }

    /// Checks the policy before the browser opens, so a blocked site gets its real reason
    /// on the home screen instead of an empty browser.
    func open(_ url: URL) {
        blocked = nil
        notice = nil
        guard let host = url.host else { return }
        switch decide(host: host) {
        case .allow: openURL = url
        case .stepUp: Task { await stepUp(to: url) }
        case .deny(let reason): blocked = BlockExplanation(host: host, reason: reason, url: url)
        }
    }

    func closeBrowser() { openURL = nil }
    func dismissBlocked() { blocked = nil }

    func handle(_ event: BrowserEvent) {
        switch event {
        case .loaded: break
        case .blocked(let url, let reason):
            let host = url.host ?? url.absoluteString
            blocked = BlockExplanation(host: host, reason: reason, url: url)
            log("blocked \(host)")
        case .contentBlocked(let host, let message):
            notice = message
            log("content blocked on \(host)")
        case .needsStepUp(let url):
            Task { await stepUp(to: url) }
        case .copyBlocked(let kind):
            notice = String(localized: "Copying is off for this site.")
            log("copy blocked (\(kind))")
        case .downloaded(let name):
            log("downloaded \(name)")
        }
    }

    /// Goes straight to Face ID / Touch ID: the system sheet already says why and offers Cancel,
    /// so an extra "Confirm it's you" dialog would only add a tap.
    func stepUp(to url: URL) async {
        guard let host = url.host else { return }
        if await authenticate(reason: String(localized: "Confirm it's you to open \(host)")) {
            lastStrongAuth = Date()
            log("step-up passed for \(host)")
            openURL = url
        } else {
            log("step-up cancelled for \(host)")
        }
    }

    private func context(for host: String) -> AccessContext {
        AccessContext(host: host, posture: posture, lastStrongAuth: lastStrongAuth, identity: identity, now: Date())
    }

    private func reevaluateOpenPage() {
        guard let host = openURL?.host else { return }
        let action = session.reevaluate(engine: engine, context: context(for: host))
        apply(action)
        // Show the specific reason (for example "update iOS") rather than a generic one.
        if case .terminate = action, case .deny(let reason) = engine.decide(context(for: host)) {
            blocked = BlockExplanation(host: host, reason: reason, url: openURL)
        }
    }

    private func apply(_ action: SessionAction) {
        switch action {
        case .keep: break
        case .applyPolicy(let policy):
            notice = policy.allowCopy ? nil : String(localized: "This page is now view-only. Copying and downloads are off.")
            log("policy changed: copy \(policy.allowCopy), download \(policy.allowDownload)")
        case .terminate(let wipe, let reason):
            openURL = nil
            notice = Copy.ended(reason)
            sessionID = UUID()
            if wipe { wipeLocalData() }
            log("session ended: \(reason) wipe=\(wipe)")
        }
    }

    /// Kill switch. Browser data is already in a non-persistent store; this also clears the
    /// default store, downloaded files, the clipboard and the device approval key.
    private func wipeLocalData() {
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                modifiedSince: .distantPast) {}
        let downloads = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.removeItem(at: downloads)
        UIPasteboard.general.items = []
        SecureEnclaveSigner.destroy()
        keyEnrolled = false
        lastStrongAuth = nil
        pendingApproval = nil
    }

    // MARK: Approvals

    func simulateSignIn() {
        guard identity == .active else { notice = String(localized: "Your account is locked, so sign-in requests are turned off."); return }
        guard keyEnrolled else { notice = String(localized: "Set up this device again to approve sign-ins."); return }
        guard fatigue.admit(at: Date()) else {
            lastOutcome = .blockedAsFatigueAttack
            notice = String(localized: "Too many sign-in requests in a few minutes, so they were blocked. If you didn't start them, tell your IT team.")
            log("approval auto-blocked: possible MFA fatigue attack")
            return
        }
        let request = backend.makeApprovalRequest()
        pendingApproval = request
        log("approval requested \(request.id.prefix(8)) for \(request.application)")
    }

    func respond(chosenNumber: Int?) async {
        guard let request = pendingApproval else { return }
        pendingApproval = nil
        let signer = self.signer
        if let link = serverLink {
            await answerOnServer(request, chosenNumber: chosenNumber, link: link)
            return
        }
        do {
            // Signing waits for Face ID, so keep it off the main thread.
            let (outcome, signed) = try await Task.detached {
                try ApprovalVerifier.decide(request: request, chosenNumber: chosenNumber, now: Date(), signer: signer)
            }.value
            lastOutcome = outcome
            if outcome == .approved { lastStrongAuth = Date() }
            log("approval \(request.id.prefix(8)): \(outcome), signature \(signed?.signature.count ?? 0) bytes")
        } catch {
            lastOutcome = .deniedByUser
            log("approval \(request.id.prefix(8)) not signed: \(error.localizedDescription)")
        }
    }

    /// Creates a fresh device key after a wipe. In production the new public key is
    /// registered with the server only after the user signs in again.
    func reenroll() {
        guard identity == .active else { return }
        if SecureEnclaveSigner.isAvailable, let hw = try? SecureEnclaveSigner() {
            signer = hw
            usingHardwareKey = true
        } else {
            signer = SoftwareSigner()
            usingHardwareKey = false
        }
        keyEnrolled = true
        log("device key re-enrolled")
    }

    // MARK: Admin simulation

    func simulateAdmin(_ kind: RevocationEvent.Kind) {
        let event = backend.event(kind)
        log("admin event #\(event.sequence): \(kind)")
        apply(session.apply(event))
        if kind == .identityUnlocked, session.identity == .active, !session.deviceRevoked {
            notice = String(localized: "Your account is unlocked. Sign in again to continue.")
        }
    }

    // MARK: Server

    static func isDemoOrganisation(_ organisation: String) -> Bool {
        organisation == PolicyDocument.sample.organisation
            || ProcessInfo.processInfo.environment["GERBANG_DEMO"] != nil
            || ProcessInfo.processInfo.environment["GERBANG_UITEST"] == "1"
    }

    /// Registers this phone's device key with the organisation's server using the setup code.
    private func enrollWithServer(_ payload: EnrollmentPayload) async {
        guard let base = GerbangClient.baseURL(for: payload.organisation) else {
            failEnrollment(.cantReachServer(host: payload.organisation))
            return
        }
        // A fresh key for every enrolment: nothing from an earlier setup carries over.
        let newSigner: ApprovalSigner
        let hardware: Bool
        if SecureEnclaveSigner.isAvailable {
            SecureEnclaveSigner.destroy()
            guard let key = try? SecureEnclaveSigner() else {
                failEnrollment(.cantReachServer(host: payload.organisation))
                return
            }
            newSigner = key
            hardware = true
        } else {
            newSigner = SoftwareSigner()
            hardware = false
        }
        let request = GerbangAPI.EnrollRequest(code: payload.code,
                                               publicKey: newSigner.publicKey.base64EncodedString(),
                                               deviceName: UIDevice.current.name,
                                               platform: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
        do {
            let reply = try await GerbangClient(baseURL: base).enroll(request)
            signer = newSigner
            usingHardwareKey = hardware
            keyEnrolled = true
            let link = ServerLink(organisation: reply.organisation, baseURL: base, deviceID: reply.deviceID,
                                  token: reply.deviceToken, cursor: 0)
            serverLink = link
            ServerLink.save(link)
            ServerLink.savedPolicy = try? JSONEncoder().encode(reply.policy)
            reloadPolicy(force: true)
            setEnrollment(.enrolled(organisation: reply.organisation, deviceID: reply.deviceID,
                                    expiresAt: Date(timeIntervalSince1970: TimeInterval(reply.expiresAt))))
            lastStrongAuth = Date()
            log("device enrolled with \(reply.organisation) as \(reply.deviceID.prefix(8))")
            startEventLoop()
        } catch GerbangClient.Failure.server(_, let body) {
            switch body.error {
            case "setup_code_used": failEnrollment(.alreadyUsed)
            case "setup_code_expired": failEnrollment(.expired(Date()))
            case "account_locked": failEnrollment(.accountLocked)
            case "setup_code_unknown": failEnrollment(.badCode)
            default: failEnrollment(.cantReachServer(host: payload.organisation))
            }
        } catch {
            failEnrollment(.cantReachServer(host: payload.organisation))
        }
    }

    private func failEnrollment(_ error: EnrollmentError) {
        setEnrollment(.notEnrolled)
        enrollmentError = error
        log("enrolment failed: \(error)")
    }

    /// Listens for the server's events: sign-in requests, policy changes and the kill switch.
    private func startEventLoop() {
        guard eventTask == nil, serverLink != nil else { return }
        eventTask = Task { [weak self] in
            var delay = 1.0
            while !Task.isCancelled {
                guard let link = self?.serverLink else { return }
                do {
                    let events = try await link.client.events(after: link.cursor, wait: 25)
                    delay = 1
                    for event in events { self?.handle(serverEvent: event) }
                } catch GerbangClient.Failure.server(let status, _) where status == 401 {
                    // The token no longer works (access ended). Keep the screen, stop listening.
                    self?.log("server refused this device's token")
                    self?.eventTask = nil
                    return
                } catch {
                    try? await Task.sleep(for: .seconds(delay))
                    delay = min(delay * 2, 60)
                }
            }
        }
    }

    private func handle(serverEvent event: GerbangAPI.DeviceEvent) {
        guard var link = serverLink, event.sequence > link.cursor else { return }
        link.cursor = event.sequence
        serverLink = link
        ServerLink.save(link)

        if let revocation = event.revocation {
            log("server event #\(event.sequence): \(revocation.kind)")
            apply(session.apply(revocation))
            if revocation.kind == .identityUnlocked, session.identity == .active, !session.deviceRevoked {
                notice = String(localized: "Your account is unlocked. Sign in again to continue.")
            }
            if revocation.kind == .deviceRevoked { endServerLink() }
            return
        }
        switch event.type {
        case .approvalRequested:
            guard let request = event.approvalRequest, !request.isExpired(at: Date()), identity == .active else { return }
            pendingApproval = request
            log("sign-in request \(request.id.prefix(8)) for \(request.application)")
        case .approvalResolved:
            if pendingApproval?.id == event.approvalID { pendingApproval = nil }
        case .policyChanged:
            Task { await refreshServerPolicy() }
        default:
            break
        }
    }

    private func refreshServerPolicy() async {
        guard let link = serverLink, let document = try? await link.client.policy() else { return }
        ServerLink.savedPolicy = try? JSONEncoder().encode(document)
        reloadPolicy(force: true)
    }

    /// The phone doesn't know the right number. It signs the pick and the server judges it.
    private func answerOnServer(_ request: ApprovalRequest, chosenNumber: Int?, link: ServerLink) async {
        let signer = self.signer
        do {
            let answer = try await Task.detached {
                try GerbangAPI.ApprovalAnswer.signed(requestID: request.id, chosenNumber: chosenNumber, at: Date(), signer: signer)
            }.value
            let reply = try await link.client.answer(request.id, answer)
            switch reply.status {
            case .approved: lastOutcome = .approved; lastStrongAuth = Date()
            case .wrongNumber: lastOutcome = .wrongNumber
            case .expired: lastOutcome = .expired
            case .blockedTooManyRequests, .blockedAccountLocked: lastOutcome = .blockedAsFatigueAttack
            case .denied, .pending: lastOutcome = .deniedByUser
            }
            log("sign-in \(request.id.prefix(8)): \(reply.status.rawValue)")
        } catch {
            notice = String(localized: "Couldn't send your answer. Check your connection and try again.")
            log("answer for \(request.id.prefix(8)) not sent: \(error)")
        }
    }

    private func endServerLink() {
        eventTask?.cancel()
        eventTask = nil
        serverLink = nil
        ServerLink.save(nil)
        reloadPolicy(force: true)
    }

    // MARK: Demo hooks (CI screenshots)

    func prepareDemo(_ mode: String) {
        if mode == "onboarding" || mode == "onboarding-error" {
            isLocked = false
            resetEnrollment()
            if mode == "onboarding-error" {
                submitEnrollment("otpauth://totp/Acme:demo?secret=JBSWY3DPEHPK3PXP")
            }
            return
        }
        // Demo state: enrolled, with access ending in 5 days so the renewal prompt shows.
        setEnrollment(.enrolled(organisation: policy.organisation, deviceID: "demo",
                                expiresAt: Date().addingTimeInterval(5 * 24 * 3600)))
        isLocked = mode == "locked"
        switch mode {
        case "approval": simulateSignIn()
        case "browser": open(policy.workspace[0].url)
        case "blocked": open(policy.workspace[3].url)
        case "stepup": open(policy.workspace[2].url)
        default: break
        }
    }

    // MARK: Audit

    func log(_ event: String) { audit.append(event, at: Date()) }

    var auditChainIntact: Bool {
        AuditLog.firstBrokenEntry(in: audit.entries, hash: { Data(SHA256.hash(data: $0)) }) == nil
    }
}

/// Persists enrolment in the Keychain (this device only), so app updates keep it.
enum EnrollmentStore {
    private static let account = "enrollment-state"

    static func load() -> EnrollmentState {
        guard let data = Keychain.load(account: account),
              let state = try? JSONDecoder().decode(EnrollmentState.self, from: data) else { return .notEnrolled }
        return state
    }

    static func save(_ state: EnrollmentState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? Keychain.save(data, account: account)
    }
}

/// Everything the "Why is this blocked?" sheet shows.
struct BlockExplanation: Identifiable, Equatable {
    let id = UUID()
    let host: String
    let title: String
    let detail: String
    let fixes: [String]
    /// Set when the site may simply be personal: one tap opens it in Safari instead.
    var safariURL: URL?

    init(host: String, title: String, detail: String, fixes: [String], safariURL: URL? = nil) {
        self.host = host
        self.title = title
        self.detail = detail
        self.fixes = fixes
        self.safariURL = safariURL
    }

    init(host: String, reason: DenyReason, url: URL? = nil) {
        switch reason {
        case .identityLocked:
            self.init(host: host, title: String(localized: "Your account is locked"),
                      detail: String(localized: "Your IT team locked your account, so all work sites are closed."),
                      fixes: [String(localized: "Contact your IT team to unlock it.")])
        case .notAllowlisted(let h):
            self.init(host: host, title: String(localized: "\(h) isn't on your work site list"),
                      detail: String(localized: "Only sites your IT team approves open here. This keeps work data from reaching other sites."),
                      fixes: [String(localized: "For work, ask your IT team to add it.")],
                      safariURL: url)
        case .devicePosture(let required, let actual, let findings):
            self.init(host: host,
                      title: String(localized: "This device doesn't meet the security rules for \(host)"),
                      detail: Copy.requirement(required) + " " + String(localized: "This device is \(PostureText.name(actual)) right now."),
                      fixes: findings.compactMap(PostureText.fix(for:)))
        }
    }

    static func == (a: BlockExplanation, b: BlockExplanation) -> Bool { a.id == b.id }
}
