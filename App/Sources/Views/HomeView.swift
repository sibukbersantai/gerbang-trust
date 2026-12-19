import GerbangTrustCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section { PostureCard(posture: model.posture, hardwareKey: model.usingHardwareKey) }

                if model.enrollment.needsRenewal(now: Date()) {
                    Section {
                        Button {
                            Task { await model.renewEnrollment() }
                        } label: {
                            Label("This iPhone's access ends soon. Renew with Face ID.", systemImage: "clock.badge.exclamationmark")
                        }
                    }
                }

                if model.policyProblem != nil {
                    Section {
                        Label("Your IT policy couldn't be read, so safe defaults are in use.", systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                    }
                }

                if !model.posture.findings.isEmpty {
                    Section("What to fix") {
                        ForEach(model.posture.findings, id: \.self) { finding in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(PostureText.title(finding)).font(.subheadline.weight(.semibold))
                                if let fix = PostureText.fix(for: finding) {
                                    Text(fix).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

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
                    Text(model.policyIsManaged ? LocalizedStringKey("Sites and rules come from your IT team's device management.")
                                               : LocalizedStringKey("Sample policy. On a managed iPhone, IT sets these through device management."))
                }

                Section("Sign-in approvals") {
                    Button("Simulate a sign-in from a laptop") { model.simulateSignIn() }
                    if let request = model.pendingApproval {
                        Text("The laptop's sign-in screen shows **\(request.numberOnSignInScreen)**. Pick it on the phone.")
                            .font(.footnote)
                    }
                    if let outcome = model.lastOutcome {
                        LabeledContent("Last result", value: String(describing: outcome))
                    }
                    if !model.keyEnrolled {
                        Button("Enrol this device again") { model.reenroll() }
                    }
                }

                Section("Admin console (simulated)") {
                    Button("Lock my ID", role: .destructive) { model.simulateAdmin(.identityLocked) }
                    Button("Unlock my ID") { model.simulateAdmin(.identityUnlocked) }
                    Button("Revoke this device", role: .destructive) { model.simulateAdmin(.deviceRevoked) }
                    Button("Sign out this session") { model.simulateAdmin(.sessionRevoked) }
                    Button("Remove this iPhone from work", role: .destructive) { model.resetEnrollment() }
                }

                Section {
                    NavigationLink("Audit log (\(model.audit.entries.count))") { AuditView() }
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
            .confirmationDialog("Confirm it's you to open \(model.stepUpHost ?? "")",
                                isPresented: Binding(get: { model.stepUpHost != nil && model.openURL == nil },
                                                     set: { if !$0 { model.cancelStepUp() } }),
                                titleVisibility: .visible) {
                Button("Use Face ID") { Task { await model.stepUp() } }
                Button("Cancel", role: .cancel) { model.cancelStepUp() }
            }
        }
    }
}

struct PostureCard: View {
    let posture: PostureAssessment
    let hardwareKey: Bool

    var color: Color {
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
            .accessibilityLabel(Text("Device score \(posture.score) out of 100"))

            VStack(alignment: .leading, spacing: 4) {
                Text("This device is \(PostureText.name(posture.level))").font(.headline)
                Text(hardwareKey ? LocalizedStringKey("Approvals are signed with a Secure Enclave key.")
                                 : LocalizedStringKey("Simulator: approvals use a software key."))
                    .font(.footnote).foregroundStyle(.secondary)
                Text("Checked \(posture.evaluatedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}
