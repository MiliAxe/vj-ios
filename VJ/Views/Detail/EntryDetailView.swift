import AVKit
import SwiftUI

struct EntryDetailView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State var entry: VJEntry
    @State private var noteText = ""
    @State private var isLocked = false
    @State private var player: AVPlayer?
    @State private var showNoteEditor = false
    @State private var showMetaEditor = false
    @State private var editTitle = ""
    @State private var editTags = ""
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            VJAmbientBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    videoSection
                    metaSection
                    noteSection
                }
                .padding()
            }
        }
        .navigationTitle(entry.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        editTitle = entry.title
                        editTags = entry.tags.joined(separator: ", ")
                        showMetaEditor = true
                    } label: {
                        Label("Edit Title & Tags", systemImage: "tag")
                    }
                    Button {
                        showNoteEditor = true
                    } label: {
                        Label("Edit Note", systemImage: "square.and.pencil")
                    }
                    Divider()
                    Button(role: .destructive) {
                        Task {
                            await appState.deleteEntry(id: entry.id)
                            dismiss()
                        }
                    } label: {
                        Label("Delete Entry", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task(id: entry.id) {
            await loadDetail()
        }
        .onDisappear {
            player?.pause()
        }
        .sheet(isPresented: $showNoteEditor) {
            NoteEditorSheet(noteText: $noteText) { updated in
                Task {
                    try? await appState.apiClient.updateNote(id: entry.id, content: updated)
                }
            }
        }
        .sheet(isPresented: $showMetaEditor) {
            NavigationStack {
                Form {
                    TextField("Title", text: $editTitle)
                    TextField("Tags (comma-separated)", text: $editTags)
                }
                .navigationTitle("Edit Metadata")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showMetaEditor = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            let tags = editTags
                                .split(separator: ",")
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                            Task {
                                if let updated = try? await appState.apiClient.updateMeta(
                                    id: entry.id,
                                    title: editTitle,
                                    tags: tags
                                ) {
                                    entry = updated
                                }
                                showMetaEditor = false
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var videoSection: some View {
        if isLocked {
            VStack(spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.largeTitle)
                    .foregroundStyle(GlassPalette.vhsYellow)
                Text("GPG-Encrypted Entry")
                    .font(.headline)
                Text("Set your passphrase in Settings to decrypt and stream this entry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(32)
            .liquidGlassCard(cornerRadius: 24)
        } else if let player {
            VideoPlayer(player: player)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        } else if let errorMessage {
            Text(errorMessage)
                .font(.caption)
                .foregroundStyle(.red)
                .padding()
                .frame(maxWidth: .infinity)
                .liquidGlassCard(cornerRadius: 20)
        } else {
            ProgressView("Preparing stream…")
                .frame(maxWidth: .infinity, minHeight: 180)
                .liquidGlassCard(cornerRadius: 20)
        }
    }

    private var metaSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                statPill(title: "Profile", value: entry.profile)
                statPill(title: "Size", value: entry.formattedSize)
                if let res = entry.resolution {
                    statPill(title: "Video", value: res)
                }
                if let fps = entry.fps {
                    statPill(title: "FPS", value: "\(fps)")
                }
            }
            if !entry.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(entry.tags, id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(GlassPalette.vhsYellow.opacity(0.18), in: Capsule())
                                .foregroundStyle(GlassPalette.vhsYellow)
                        }
                    }
                }
            }
        }
        .padding()
        .liquidGlassCard(cornerRadius: 20)
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Note", systemImage: "note.text")
                    .font(.headline)
                Spacer()
                Button("Edit") { showNoteEditor = true }
                    .font(.caption.weight(.semibold))
            }
            if noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("No note attached yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text(noteText)
                    .font(.body)
                    .textSelection(.enabled)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(cornerRadius: 20)
    }

    private func loadDetail() async {
        do {
            let detail = try await appState.apiClient.entryDetail(id: entry.id)
            entry = detail.entry
            noteText = detail.note
            isLocked = detail.locked

            if !detail.locked, let url = appState.apiClient.videoStreamURL(for: entry.id) {
                var headers: [String: String] = [:]
                if !appState.gpgPassphrase.isEmpty {
                    headers["X-VJ-Passphrase"] = appState.gpgPassphrase
                }
                let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
