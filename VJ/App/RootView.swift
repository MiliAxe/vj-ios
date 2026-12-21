import SwiftUI

enum VJTab: String, CaseIterable, Identifiable {
    case timeline
    case record
    case stats
    case settings

    var id: String { rawValue }

    var label: String {
        switch self {
        case .timeline: return "Timeline"
        case .record: return "Record"
        case .stats: return "Stats"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .timeline: return "film.stack"
        case .record: return "video.circle.fill"
        case .stats: return "chart.bar.xaxis"
        case .settings: return "gearshape.fill"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedTab: VJTab = .timeline
    @State private var selectedEntry: VJEntry?

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    var body: some View {
        Group {
            if isPad {
                iPadLayout
            } else {
                iPhoneLayout
            }
        }
        .onChange(of: appState.requestedTab) { _, tab in
            guard let tab else { return }
            selectedTab = tab
            appState.requestedTab = nil
        }
        .onChange(of: appState.requestedEntryID) { _, id in
            guard let id else { return }
            if let match = appState.entries.first(where: { $0.id == id }) {
                selectedTab = .timeline
                selectedEntry = match
            }
            appState.requestedEntryID = nil
        }
        .onChange(of: appState.requestedRandom) { _, flag in
            guard flag else { return }
            if let pick = appState.entries.randomElement() {
                selectedTab = .timeline
                selectedEntry = pick
            }
            appState.requestedRandom = false
        }
    }

    private var iPhoneLayout: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                TimelineView(selectedEntry: $selectedEntry)
                    .navigationDestination(item: $selectedEntry) { entry in
                        EntryDetailView(entry: entry)
                    }
            }
            .tabItem { Label(VJTab.timeline.label, systemImage: VJTab.timeline.systemImage) }
            .tag(VJTab.timeline)

            RecordView()
                .tabItem { Label(VJTab.record.label, systemImage: VJTab.record.systemImage) }
                .tag(VJTab.record)

            NavigationStack {
                StatsView()
            }
            .tabItem { Label(VJTab.stats.label, systemImage: VJTab.stats.systemImage) }
            .tag(VJTab.stats)

            NavigationStack {
                SettingsView()
            }
            .tabItem { Label(VJTab.settings.label, systemImage: VJTab.settings.systemImage) }
            .tag(VJTab.settings)
        }
        .vjTabBarMinimize()
    }

    private var iPadLayout: some View {
        NavigationSplitView {
            List(VJTab.allCases, selection: Binding(
                get: { selectedTab },
                set: { if let v = $0 { selectedTab = v } }
            )) { tab in
                Label(tab.label, systemImage: tab.systemImage)
                    .tag(tab)
            }
            .navigationTitle("vj")
        } detail: {
            switch selectedTab {
            case .timeline:
                NavigationStack {
                    TimelineView(selectedEntry: $selectedEntry)
                        .navigationDestination(item: $selectedEntry) { entry in
                            EntryDetailView(entry: entry)
                        }
                }
            case .record:
                RecordView()
            case .stats:
                NavigationStack { StatsView() }
            case .settings:
                NavigationStack { SettingsView() }
            }
        }
    }
}
