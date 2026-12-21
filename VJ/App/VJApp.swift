import SwiftUI

@main
struct VJApp: App {
    @StateObject private var appState = AppState()

    private var preferredScheme: ColorScheme? {
        switch appState.appearanceMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .preferredColorScheme(preferredScheme)
                .task {
                    if appState.isConfigured {
                        await appState.refreshAll()
                    }
                }
        }
    }
}
