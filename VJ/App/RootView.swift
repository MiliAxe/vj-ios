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
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var appState: AppState
    @State private var selectedTab: VJTab = .timeline
    @State private var selectedEntry: VJEntry?

    var body: some View {
        if horizontalSizeClass == .regular {
            iPadLayout
        } else {
            iPhoneLayout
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
        } content: {
            switch selectedTab {
            case .timeline:
                TimelineView(selectedEntry: $selectedEntry)
            case .record:
                RecordView()
            case .stats:
                StatsView()
            case .settings:
                SettingsView()
            }
        } detail: {
            if selectedTab == .timeline, let entry = selectedEntry {
                EntryDetailView(entry: entry)
            } else {
                ContentUnavailableView(
                    "Select an Entry",
                    systemImage: "film.stack",
                    description: Text("Pick a video journal entry from the timeline to watch, read, or edit notes.")
                )
            }
        }
    }
}
