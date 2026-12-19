import SwiftUI

@main
struct GerbangTrustApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(model)
                .task {
                    // Lets CI open a screen for screenshots: SIMCTL_CHILD_GERBANG_DEMO=approval|browser|blocked
                    switch ProcessInfo.processInfo.environment["GERBANG_DEMO"] {
                    case "approval": model.simulateSignIn()
                    case "browser": model.open(DemoBackend.workspace[0].url)
                    case "blocked": model.open(DemoBackend.workspace[3].url)
                    case "stepup": model.open(DemoBackend.workspace[2].url)
                    default: break
                    }
                }
        }
    }
}
