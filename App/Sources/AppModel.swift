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
    // Policy and posture
    let engine = PolicyEngine(rules: DemoBackend.rules)
    private(set) var signals: PostureSignals
    private(set) var posture: PostureAssessment
    private(set) var lastStrongAuth: Date?

    // Session
    private(set) var session = SessionGuard(initialPolicy: .strict)
    private(set) var sessionID = UUID()          // a new ID gives the browser a fresh, empty data store
    private(set) var openURL: URL?
    private(set) var banner: String?
    private(set) var stepUpHost: String?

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

    init() {
        let s = PostureCollector.collect()
        signals = s
        posture = PostureEvaluator.assess(s, baseline: DemoBackend.baseline, now: Date())
        if SecureEnclaveSigner.isAvailable, let hw = try? SecureEnclaveSigner() {
            signer = hw
            usingHardwareKey = true
        } else {
            signer = SoftwareSigner()
            usingHardwareKey = false
        }
        log("app started, posture \(posture.level) score \(posture.score)")
        watchDevice()
    }

    // MARK: Posture

    func refreshPosture(reason: String) {
        signals = PostureCollector.collect()
        posture = PostureEvaluator.assess(signals, baseline: DemoBackend.baseline, now: Date())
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
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPosture(reason: "app became active") }
        })
    }

    // MARK: Browsing

    var identity: IdentityState { session.deviceRevoked ? .revoked : session.identity }

    func decide(host: String) -> AccessDecision {
        let decision = engine.decide(AccessContext(host: host, posture: posture, lastStrongAuth: lastStrongAuth,
                                                   identity: identity, now: Date()))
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
        banner = nil
        guard let host = url.host else { return }
        switch decide(host: host) {
        case .allow: openURL = url
        case .stepUp: stepUpHost = host
        case .deny(let reason): banner = BrowserEvent.describe(reason)
        }
    }

    func closeBrowser() { openURL = nil }

    func handle(_ event: BrowserEvent) {
        switch event {
        case .loaded: break
        case .blocked(let host, let reason):
            banner = reason
            log("blocked \(host)")
        case .needsStepUp(let host):
            stepUpHost = host
        case .copyBlocked(let kind):
            banner = "Copying is turned off for this site."
            log("copy blocked (\(kind))")
        case .downloaded(let name):
            log("downloaded \(name)")
        }
    }

    func stepUp() async {
        let context = LAContext()
        context.localizedFallbackTitle = "Use Passcode"
        do {
            _ = try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                                 localizedReason: "Confirm it's you to open this site")
            lastStrongAuth = Date()
            log("step-up passed")
            if let host = stepUpHost { stepUpHost = nil; openURL = URL(string: "https://\(host)/") }
        } catch {
            log("step-up failed")
            stepUpHost = nil
        }
    }

    func cancelStepUp() { stepUpHost = nil }

    private func context(for host: String) -> AccessContext {
        AccessContext(host: host, posture: posture, lastStrongAuth: lastStrongAuth, identity: identity, now: Date())
    }

    private func reevaluateOpenPage() {
        guard let host = openURL?.host else { return }
        let action = session.reevaluate(engine: engine, context: context(for: host))
        apply(action)
        // Show the specific reason (for example "update iOS") rather than a generic one.
        if case .terminate = action, case .deny(let reason) = engine.decide(context(for: host)) {
            banner = BrowserEvent.describe(reason)
        }
    }

    private func apply(_ action: SessionAction) {
        switch action {
        case .keep: break
        case .applyPolicy(let policy):
            banner = policy.allowCopy ? nil : "Protection raised: this page is now view-only."
            log("policy changed: copy \(policy.allowCopy), download \(policy.allowDownload)")
        case .terminate(let wipe, let reason):
            openURL = nil
            banner = reason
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
        guard identity == .active else { banner = "Account is locked; no approvals accepted."; return }
        guard keyEnrolled else { banner = "This device's key was wiped. Enrol it again first."; return }
        guard fatigue.admit(at: Date()) else {
            lastOutcome = .blockedAsFatigueAttack
            banner = "Several sign-in requests came in a few minutes. They were blocked automatically and your admin was told."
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
            banner = "Account unlocked. Sign in again to continue."
        }
    }

    // MARK: Audit

    func log(_ event: String) { audit.append(event, at: Date()) }

    var auditChainIntact: Bool {
        AuditLog.firstBrokenEntry(in: audit.entries, hash: { Data(SHA256.hash(data: $0)) }) == nil
    }
}
