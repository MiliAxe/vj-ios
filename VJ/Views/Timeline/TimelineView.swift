import SwiftUI

struct TimelineView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var selectedEntry: VJEntry?

    @State private var searchText = ""
    @State private var selectedTag: String?
    @State private var showEncryptedOnly = false

    private var allTags: [String] {
        Array(Set(appState.entries.flatMap(\.tags))).sorted()
    }

    private var filteredEntries: [VJEntry] {
        appState.entries.filter { entry in
            if showEncryptedOnly && !entry.isEncrypted { return false }
            if let tag = selectedTag, !entry.tags.contains(tag) { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let matchTitle = entry.title.lowercased().contains(q)
                let matchID = entry.id.lowercased().contains(q)
                let matchTag = entry.tags.contains { $0.lowercased().contains(q) }
                let matchNote = (entry.notePreview ?? "").lowercased().contains(q)
                return matchTitle || matchID || matchTag || matchNote
            }
            return true
        }
    }

    var body: some View {
        ZStack {
            VJAmbientBackground()

            if appState.entries.isEmpty && !appState.isLoading {
                ContentUnavailableView {
                    Label(
                        appState.isConfigured ? "No Entries Yet" : "Local Journal Ready",
                        systemImage: appState.isConfigured ? "video.slash" : "film.stack"
                    )
                } description: {
                    Text(
                        appState.isConfigured
                            ? (appState.lastError ?? "Record your first clip or pull to refresh.")
                            : "Record offline right now with Hardware HEVC, or connect to `vj serve` in Settings to sync."
                    )
                }
            } else {
                List {
                    statusHeader
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))

                    if !allTags.isEmpty {
                        tagFilterBar
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 6, trailing: 16))
                    }

                    ForEach(filteredEntries) { entry in
                        Button {
                            selectedEntry = entry
                        } label: {
                            EntryCardView(entry: entry)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .contextMenu {
                            let isPinned = appState.localLibrary.record(for: entry.id)?.pinnedOffline == true
                            Button {
                                Task {
                                    if isPinned {
                                        appState.localLibrary.removeLocalVideo(id: entry.id)
                                    } else {
                                        await appState.pinEntryOffline(id: entry.id)
                                    }
                                }
                            } label: {
                                Label(
                                    isPinned ? "Unpin & Evict Video" : "Keep Offline",
                                    systemImage: isPinned ? "pin.slash" : "pin.fill"
                                )
                            }
                            Button(role: .destructive) {
                                Task { await appState.deleteEntry(id: entry.id) }
                            } label: {
                                Label("Delete Entry", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable {
                    let work = Task { @MainActor in
                        await appState.refreshAll()
                    }
                    try? await Task.sleep(for: .milliseconds(400))
                    await work.value
                }
            }
        }
        .navigationTitle("Journal")
        .searchable(text: $searchText, prompt: "Search title, date, #tag, note")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showEncryptedOnly.toggle()
                } label: {
                    Image(systemName: showEncryptedOnly ? "lock.fill" : "lock.open")
                        .foregroundStyle(showEncryptedOnly ? GlassPalette.vhsYellow : .primary)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await appState.refreshAll() }
                } label: {
                    if appState.isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }

    private var statusHeader: some View {
        HStack {
            HStack(spacing: 6) {
                Circle()
                    .fill(appState.isConnected ? GlassPalette.phosphorGreen : GlassPalette.amberCRT)
                    .frame(width: 8, height: 8)
                Text(appState.isConnected ? "Synced" : "Offline Library")
                    .font(.caption.weight(.semibold))
            }
            if appState.localLibrary.pendingSyncCount > 0 {
                Text("• \(appState.localLibrary.pendingSyncCount) pending")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(GlassPalette.cyanDeck)
            }
            Spacer()
            Text("\(filteredEntries.count) entries")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlassCapsule()
    }

    private var tagFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(label: "All", active: selectedTag == nil) {
                    selectedTag = nil
                }
                ForEach(allTags, id: \.self) { tag in
                    chip(label: "#\(tag)", active: selectedTag == tag) {
                        selectedTag = (selectedTag == tag) ? nil : tag
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(active ? .black : .primary)
                .background(
                    active ? GlassPalette.vhsYellow : Color(.secondarySystemFill),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }
}
