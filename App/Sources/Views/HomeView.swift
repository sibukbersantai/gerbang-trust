import GerbangTrustCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmLeave = false

    var body: some View {
        NavigationStack {
            List {
                Section { PostureCard(posture: model.posture, hardwareKey: model.usingHardwareKey, identity: model.identity) }

                if model.enrollment.needsRenewal(now: Date()) {
                    Section {
                        Button {
                            Task { await model.renewEnrollment() }
                        } label: {
                            Label(renewalText, systemImage: "clock.badge.exclamationmark")
                        }
                    }
                }

                if model.policyProblem != nil {
                    Section {
                        Label("Your IT team's settings couldn't be read, so the safest settings are in use.", systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                    }
                }

                // Split what blocks access from what is only advice, so users know what matters.
                findingSection("Needs your attention", findings: model.posture.findings.filter { $0.ceiling < .trusted })
                findingSection("Recommended", findings: model.posture.findings.filter { $0.ceiling == .trusted })

                if let notice = model.notice {
                    Section { Label(notice, systemImage: "exclamationmark.shield").font(.subheadline) }
                }

                Section {
                    ForEach(Array(model.policy.workspace.enumerated()), id: \.offset) { _, item in
                        Button { model.open(item.url) } label: {
                            LabeledContent(item.title, value: item.url.host ?? "")
                        }
                        .disabled(model.identity != .active)
                    }
                } header: {
                    Text("Workspace")
                } footer: {
                    Text(model.policyIsManaged ? LocalizedStringKey("Your IT team manages these sites and their rules.")
                                               : LocalizedStringKey("Sample sites for this demo. On a company device, your IT team sets them."))
                }

                if model.isDemo {
                    Section("Sign-in requests (demo)") {
                        Button("Send a test sign-in request") { model.simulateSignIn() }
                        if let request = model.pendingApproval, request.numberOnSignInScreen != 0 {
                            Text("The other screen shows **\(request.numberOnSignInScreen)**. Tap the same number here.")
                                .font(.footnote)
                        }
                        if let outcome = model.lastOutcome {
                            LabeledContent("Last request", value: Copy.result(outcome))
                        }
                        if !model.keyEnrolled {
                            Button("Set up this device again") { model.reenroll() }
                        }
                    }

                    Section("IT team actions (demo)") {
                        Button("Lock my account", role: .destructive) { model.simulateAdmin(.identityLocked) }
                        Button("Unlock my account") { model.simulateAdmin(.identityUnlocked) }
                        Button("Remove this device's access", role: .destructive) { model.simulateAdmin(.deviceRevoked) }
                        Button("Sign me out remotely") { model.simulateAdmin(.sessionRevoked) }
                        Button("Reset setup on this device", role: .destructive) { model.resetEnrollment() }
                    }
                } else {
                    Section {
                        if let outcome = model.lastOutcome {
                            LabeledContent("Last request", value: Copy.result(outcome))
                        }
                        Button("Leave this organisation", role: .destructive) { confirmLeave = true }
                            .confirmationDialog("Leave this organisation?", isPresented: $confirmLeave, titleVisibility: .visible) {
                                Button("Leave and remove work data", role: .destructive) { model.resetEnrollment() }
                            } message: {
                                Text("To come back, you'll need a new setup code from your IT team.")
                            }
                    } header: {
                        Text("Sign-in requests")
                    } footer: {
                        Text("When you sign in somewhere that uses this device, the request appears here.")
                    }
                }

                Section {
                    NavigationLink("Activity log (\(model.audit.entries.count))") { AuditView() }
                }
            }
            .navigationTitle("Gerbang Trust")
            .refreshable { model.refreshPosture(reason: "manual re-check") }
            .fullScreenCover(isPresented: Binding(get: { model.openURL != nil },
                                                  set: { if !$0 { model.closeBrowser() } })) {
                BrowserScreen()
            }
            .sheet(item: Binding(get: { model.openURL == nil ? model.blocked : nil },
                                 set: { if $0 == nil { model.dismissBlocked() } })) { explanation in
                BlockedSheet(explanation: explanation) { model.dismissBlocked() }
            }
            .sheet(item: Binding(get: { model.pendingApproval }, set: { _ in })) { request in
                ApprovalSheet(request: request)
                    .interactiveDismissDisabled()
            }
        }
    }
}

extension HomeView {
    private var renewalText: String {
        if case .enrolled(_, _, let expiresAt) = model.enrollment {
            return String(localized: "Access on this device ends \(expiresAt.formatted(date: .abbreviated, time: .omitted)). Tap to renew.")
        }
        return ""
    }

    @ViewBuilder
    private func findingSection(_ title: LocalizedStringKey, findings: [PostureFinding]) -> some View {
        if !findings.isEmpty {
            Section(title) {
                ForEach(findings, id: \.self) { finding in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PostureText.title(finding)).font(.subheadline.weight(.semibold))
                        if let fix = PostureText.fix(for: finding) {
                            Text(fix).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

struct PostureCard: View {
    let posture: PostureAssessment
    let hardwareKey: Bool
    /// A locked account or removed device overrides the device's own trust: nothing can open.
    var identity: IdentityState = .active

    var color: Color {
        if identity != .active { return .red }
        switch posture.level {
        case .trusted: return .green
        case .limited: return .orange
        case .untrusted: return .red
        }
    }

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(color.opacity(0.2), lineWidth: 8)
                Circle().trim(from: 0, to: CGFloat(posture.score) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(posture.score)").font(.title2.bold().monospacedDigit())
            }
            .frame(width: 64, height: 64)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Security score \(posture.score) out of 100"))

            VStack(alignment: .leading, spacing: 4) {
                switch identity {
                case .locked:
                    Label("Your account is locked", systemImage: "lock.fill").font(.headline).foregroundStyle(.red)
                    Text("Work sites are closed. Contact your IT team to unlock your account.")
                        .font(.footnote).foregroundStyle(.secondary)
                case .revoked:
                    Label("This device's access was removed", systemImage: "xmark.shield.fill").font(.headline).foregroundStyle(.red)
                    Text("Work sites are closed on this device. Contact your IT team to set it up again.")
                        .font(.footnote).foregroundStyle(.secondary)
                case .active:
                    Text("This device is \(PostureText.name(posture.level))").font(.headline)
                    Text(Copy.meaning(of: posture.level)).font(.footnote).foregroundStyle(.secondary)
                }
                Text(hardwareKey ? LocalizedStringKey("Sign-in approvals use this device's security chip.")
                                 : LocalizedStringKey("Simulator: sign-in approvals use a test key."))
                    .font(.caption).foregroundStyle(.secondary)
                Text("Security score \(posture.score)/100 · Last checked \(posture.evaluatedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}
