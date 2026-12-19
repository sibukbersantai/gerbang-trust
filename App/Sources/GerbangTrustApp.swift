import SwiftUI

@main
struct GerbangTrustApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task {
                    // Lets CI open a screen for screenshots, e.g. SIMCTL_CHILD_GERBANG_DEMO=approval
                    if let mode = ProcessInfo.processInfo.environment["GERBANG_DEMO"] {
                        model.prepareDemo(mode)
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.sceneDidEnterBackground()
            case .active: model.sceneDidBecomeActive()
            default: break
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            switch model.enrollment {
            case .enrolled:
                HomeView()
            case .notEnrolled, .denied, .pendingApproval:
                OnboardingView()
            }

            if model.isLocked {
                LockView().transition(.opacity)
            }
            // The app switcher snapshot must not show work content.
            if scenePhase != .active && !model.isLocked {
                PrivacyCover()
            }
        }
        .animation(.default, value: model.isLocked)
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThickMaterial)
            Image(systemName: "lock.shield.fill").font(.system(size: 56)).foregroundStyle(.secondary)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "lock.shield.fill").font(.system(size: 64)).foregroundStyle(.tint)
            Text("Gerbang Trust is locked").font(.title2.bold())
            Text("Your work sites stay hidden until you unlock.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
            Button {
                Task { await model.unlock() }
            } label: {
                Label(String(localized: "Unlock with \(Copy.unlockMethod)"), systemImage: "lock.open").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        // Ask right away; the button stays for a retry after Cancel.
        .task { if model.autoUnlock { await model.unlock() } }
    }
}
