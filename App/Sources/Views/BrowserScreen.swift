import GerbangTrustCore
import SwiftUI

struct BrowserScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var controller = BrowserController()

    var body: some View {
        let policy = model.currentPolicy
        NavigationStack {
            ZStack(alignment: .top) {
                if let url = model.openURL {
                    SecureWebView(url: url, policy: policy, controller: controller,
                                  decide: { model.decide(host: $0) },
                                  onEvent: { model.handle($0) })
                        // A new session ID means a brand-new, empty web data store.
                        .id("\(model.sessionID)|\(url.absoluteString)")
                        .ignoresSafeArea(edges: .bottom)
                }
                if controller.isLoading {
                    ProgressView(value: controller.progress)
                        .progressViewStyle(.linear)
                        .accessibilityLabel(Text("Loading"))
                }
                // iOS can't stop recording, so hide the content while it happens.
                if !policy.allowScreenCapture && model.posture.findings.contains(.screenCaptured) {
                    ContentUnavailableView("Hidden while your screen is shared",
                                           systemImage: "eye.slash",
                                           description: Text("Stop screen recording, mirroring or AirPlay to see this page."))
                        .background(.regularMaterial)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let notice = model.notice {
                    Text(notice).font(.footnote).padding(8).frame(maxWidth: .infinity)
                        .background(.yellow.opacity(0.25))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        Image(systemName: policy.allowCopy ? "lock.open" : "lock.fill")
                        Text(controller.host ?? model.openURL?.host ?? "").font(.subheadline).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(policy.allowCopy ? Text("Copying allowed") : Text("View-only: copying is off"))
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { controller.goBack() } label: { Image(systemName: "chevron.backward") }
                        .disabled(!controller.canGoBack)
                        .accessibilityLabel(Text("Back"))
                    Spacer()
                    Button { controller.goForward() } label: { Image(systemName: "chevron.forward") }
                        .disabled(!controller.canGoForward)
                        .accessibilityLabel(Text("Forward"))
                    Spacer()
                    Button { controller.find() } label: { Image(systemName: "text.magnifyingglass") }
                        .accessibilityLabel(Text("Find on page"))
                    Spacer()
                    Button { controller.reload() } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel(Text("Reload"))
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Confirm it's you to open \(model.stepUpHost ?? "")",
                                isPresented: Binding(get: { model.stepUpHost != nil },
                                                     set: { if !$0 { model.cancelStepUp() } }),
                                titleVisibility: .visible) {
                Button(Copy.confirmButton) { Task { await model.stepUp() } }
                Button("Cancel", role: .cancel) { model.cancelStepUp() }
            }
            .sheet(item: Binding(get: { model.blocked }, set: { if $0 == nil { model.dismissBlocked() } })) { explanation in
                BlockedSheet(explanation: explanation) { model.dismissBlocked() }
            }
        }
    }
}
