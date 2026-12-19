import SwiftUI

@main
struct GerbangTrustApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(model)
                .task {
                    // Lets CI open a screen for screenshots: SIMCTL_CHILD_GERBANG_DEMO=approval
                    if ProcessInfo.processInfo.environment["GERBANG_DEMO"] == "approval" {
                        model.simulateSignIn()
                    }
                }
        }
    }
}
