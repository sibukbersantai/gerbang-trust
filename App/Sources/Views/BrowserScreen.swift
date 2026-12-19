import GerbangTrustCore
import SwiftUI

struct BrowserScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let policy = model.currentPolicy
        NavigationStack {
            ZStack {
                if let url = model.openURL {
                    SecureWebView(url: url, policy: policy,
                                  decide: { model.decide(host: $0) },
                                  onEvent: { model.handle($0) })
                        // A new session ID means a brand-new, empty web data store.
                        .id("\(model.sessionID)|\(url.absoluteString)")
                        .ignoresSafeArea(edges: .bottom)
                }
                // iOS can't stop recording, so hide the content while it happens.
                if !policy.allowScreenCapture && model.posture.findings.contains(.screenCaptured) {
                    ContentUnavailableView("Hidden while the screen is recorded",
                                           systemImage: "eye.slash",
                                           description: Text("Stop recording or mirroring to see this page."))
                        .background(.regularMaterial)
                }
            }
            .safeAreaInset(edge: .top) {
                if let banner = model.banner {
                    Text(banner).font(.footnote).padding(8).frame(maxWidth: .infinity)
                        .background(.yellow.opacity(0.25))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        Image(systemName: policy.allowCopy ? "lock.open" : "lock.fill")
                        Text(model.openURL?.host ?? "").font(.subheadline)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(policy.allowCopy ? "Copying allowed" : "View only")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Confirm it's you to open \(model.stepUpHost ?? "this site")",
                                isPresented: Binding(get: { model.stepUpHost != nil },
                                                     set: { if !$0 { model.cancelStepUp() } }),
                                titleVisibility: .visible) {
                Button("Use Face ID") { Task { await model.stepUp() } }
                Button("Cancel", role: .cancel) { model.cancelStepUp() }
            }
        }
    }
}
