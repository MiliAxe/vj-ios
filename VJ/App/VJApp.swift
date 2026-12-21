import SwiftUI

@main
struct VJApp: App {
    @Environment(\.scenePhase) private var scenePhase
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
                .onOpenURL { url in
                    appState.handleDeepLink(url)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        appState.syncFromSharedStore()
                    }
                }
                .task {
                    appState.syncFromSharedStore()
                    if appState.isConfigured {
                        await appState.refreshAll()
                    }
                }
        }
    }
}
