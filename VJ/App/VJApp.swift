import SwiftUI

@main
struct VJApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .task {
                    if appState.isConfigured {
                        await appState.refreshAll()
                    }
                }
        }
    }
}
