import SwiftUI

struct EntryCardView: View {
    let entry: VJEntry
    @EnvironmentObject private var appState: AppState
    @State private var thumbData: Data?

    var body: some View {
        HStack(spacing: 14) {
            thumbnail
                .frame(width: 108, height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if entry.isEncrypted {
                        Image(systemName: "lock.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(5)
                            .background(GlassPalette.vhsYellow, in: Circle())
                            .padding(5)
                    }
                }

            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title)
                    .font(.headline)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Label(entry.timestamp, systemImage: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(entry.profile.uppercased())
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(GlassPalette.vhsYellow.opacity(0.18), in: Capsule())
                        .foregroundStyle(GlassPalette.vhsYellow)

                    Text(entry.formattedSize)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)

                    if entry.hasNote {
                        Image(systemName: "note.text")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    if let rec = appState.localLibrary.record(for: entry.id) {
                        if rec.syncState == .pendingUpload {
                            Image(systemName: "icloud.and.arrow.up")
                                .font(.caption2)
                                .foregroundStyle(GlassPalette.cyanDeck)
                        } else if rec.pinnedOffline {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(GlassPalette.vhsYellow)
                        } else if appState.localLibrary.hasLocalVideo(for: entry.id) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if !entry.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(entry.tags.prefix(3), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 20, interactive: true)
        .task(id: "\(entry.id)-\(entry.hasThumb)") {
            guard entry.hasThumb, thumbData == nil else { return }
            if let local = appState.localLibrary.loadLocalThumb(for: entry.id) {
                thumbData = local
                return
            }
            if let remote = try? await appState.apiClient.fetchThumbnailData(id: entry.id) {
                appState.localLibrary.saveLocalThumb(remote, for: entry.id)
                thumbData = remote
            }
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let thumbData, let img = UIImage(data: thumbData) {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                LinearGradient(
                    colors: [Color.white.opacity(0.08), Color.white.opacity(0.02)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: entry.isEncrypted ? "lock.rectangle" : "film")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
