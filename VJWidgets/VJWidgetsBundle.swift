import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Timeline Provider

struct VJEntryTimeline: TimelineEntry {
    let date: Date
    let snapshot: VJWidgetSnapshot
    let latestThumb: Data?
    let randomThumb: Data?
}

struct VJTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> VJEntryTimeline {
        var sample = VJWidgetSnapshot.empty
        sample.totalEntries = 42
        sample.totalBytes = 128_000_000
        sample.currentStreak = 7
        sample.longestStreak = 14
        sample.recordedToday = true
        sample.topProfiles = [
            VJProfileSnapshot(name: "terry", count: 24, sizeBytes: 42_000_000),
            VJProfileSnapshot(name: "potato", count: 12, sizeBytes: 12_000_000),
            VJProfileSnapshot(name: "balanced", count: 6, sizeBytes: 74_000_000)
        ]
        sample.latestEntry = VJEntrySnapshot(
            id: "1405-09-30_19-00-00",
            title: "Evening Check-in",
            timestamp: "1405-09-30",
            profile: "terry",
            sizeBytes: 2_400_000,
            isEncrypted: false
        )
        return VJEntryTimeline(date: Date(), snapshot: sample, latestThumb: nil, randomThumb: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (VJEntryTimeline) -> Void) {
        let snap = VJSharedStore.load()
        completion(
            VJEntryTimeline(
                date: Date(),
                snapshot: snap,
                latestThumb: VJSharedStore.loadThumbData(filename: "latest_thumb.jpg"),
                randomThumb: VJSharedStore.loadThumbData(filename: "random_thumb.jpg")
            )
        )
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<VJEntryTimeline>) -> Void) {
        let snap = VJSharedStore.load()
        let entry = VJEntryTimeline(
            date: Date(),
            snapshot: snap,
            latestThumb: VJSharedStore.loadThumbData(filename: "latest_thumb.jpg"),
            randomThumb: VJSharedStore.loadThumbData(filename: "random_thumb.jpg")
        )
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

// MARK: - Helpers

private extension View {
    @ViewBuilder
    func vjWidgetBackground() -> some View {
        self.containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color(red: 0.06, green: 0.07, blue: 0.09), Color(red: 0.03, green: 0.04, blue: 0.05)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

// MARK: - 1. Streak & Quick Record (Small)

struct StreakQuickRecordView: View {
    let entry: VJEntryTimeline

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("vj")
                    .font(.system(.caption, design: .monospaced).weight(.bold))
                    .foregroundStyle(entry.snapshot.accentColor)
                Spacer()
                Circle()
                    .fill(entry.snapshot.recordedToday ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(entry.snapshot.accentColor)
                    .font(.title3)
                Text("\(entry.snapshot.currentStreak)")
                    .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                Text("d")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }

            Text(
                entry.snapshot.totalEntries > 0
                    ? (entry.snapshot.recordedToday ? "Recorded today" : "Not recorded yet")
                    : (VJAppGroup.isSharedContainerAvailable ? "Open vj to sync" : "No group: \(VJAppGroup.id.suffix(10))")
            )
            .font(.caption2)
            .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            Link(destination: URL(string: "vj://record")!) {
                Label("Record", systemImage: "video.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(entry.snapshot.accentColor, in: Capsule())
            }
        }
        .vjWidgetBackground()
    }
}

struct StreakQuickRecordWidget: Widget {
    let kind = "StreakQuickRecordWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: VJTimelineProvider()) { entry in
            StreakQuickRecordView(entry: entry)
        }
        .configurationDisplayName("Streak & Record")
        .description("Track your daily streak and jump straight into recording.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - 2. Activity Heatmap (Medium / Large)

struct ActivityHeatmapView: View {
    @Environment(\.widgetFamily) private var family
    let entry: VJEntryTimeline

    private var columnsCount: Int {
        family == .systemLarge ? 20 : 14
    }

    private func dateKey(daysAgo: Int) -> String {
        let cal = Calendar.current
        let d = cal.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: d)
    }

    private func cellColor(count: Int) -> Color {
        if count <= 0 { return Color.white.opacity(0.10) }
        if count == 1 { return entry.snapshot.accentColor.opacity(0.45) }
        if count == 2 { return entry.snapshot.accentColor.opacity(0.75) }
        return entry.snapshot.accentColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Activity", systemImage: "calendar")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(entry.snapshot.currentStreak)d streak · \(entry.snapshot.totalEntries) total")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            let rows = family == .systemLarge ? 7 : 7
            let cols = columnsCount
            HStack(spacing: 4) {
                ForEach(0..<cols, id: \.self) { col in
                    VStack(spacing: 4) {
                        ForEach(0..<rows, id: \.self) { row in
                            let daysAgo = (cols - 1 - col) * rows + (rows - 1 - row)
                            let c = entry.snapshot.dailyCounts[dateKey(daysAgo: daysAgo)] ?? 0
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(cellColor(count: c))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .vjWidgetBackground()
    }
}

struct ActivityHeatmapWidget: Widget {
    let kind = "ActivityHeatmapWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: VJTimelineProvider()) { entry in
            ActivityHeatmapView(entry: entry)
        }
        .configurationDisplayName("Activity Heatmap")
        .description("Contribution grid of your video journal entries.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: - 3. Latest Memory (Small / Medium)

struct LatestMemoryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: VJEntryTimeline

    var body: some View {
        let item = entry.snapshot.latestEntry
        let targetURL = URL(string: item.map { "vj://entry/\($0.id)" } ?? "vj://timeline")!

        Link(destination: targetURL) {
            if family == .systemSmall {
                ZStack(alignment: .bottomLeading) {
                    thumbView(data: entry.latestThumb)
                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item?.title ?? "No entries")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(item?.timestamp ?? "Open vj to sync")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    .padding(10)
                }
            } else {
                HStack(spacing: 12) {
                    thumbView(data: entry.latestThumb)
                        .frame(width: 112, height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("LATEST ENTRY")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(entry.snapshot.accentColor)
                        Text(item?.title ?? "No entries yet")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(item?.timestamp ?? "Sync in vj")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        if let item {
                            Text("\(item.profile.uppercased()) · \(item.formattedSize)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .vjWidgetBackground()
    }

    @ViewBuilder
    private func thumbView(data: Data?) -> some View {
        if let data, let uiImg = UIImage(data: data) {
            Image(uiImage: uiImg)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Color.white.opacity(0.08)
                Image(systemName: "film.stack")
                    .font(.title2)
                    .foregroundStyle(entry.snapshot.accentColor.opacity(0.8))
            }
        }
    }
}

struct LatestMemoryWidget: Widget {
    let kind = "LatestMemoryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: VJTimelineProvider()) { entry in
            LatestMemoryView(entry: entry)
        }
        .configurationDisplayName("Latest Memory")
        .description("Quick glance at your most recent journal entry.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - 4. Storage & Profiles (Medium)

struct StorageProfilesView: View {
    let entry: VJEntryTimeline

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Storage", systemImage: "internaldrive")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                Text(entry.snapshot.formattedTotalSize)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(entry.snapshot.accentColor)
            }

            if entry.snapshot.topProfiles.isEmpty {
                Text("\(entry.snapshot.totalEntries) entries synced")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                let maxCount = max(1, entry.snapshot.topProfiles.map(\.count).max() ?? 1)
                ForEach(entry.snapshot.topProfiles.prefix(3)) { prof in
                    HStack(spacing: 8) {
                        Text(prof.name)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 64, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.10))
                                Capsule()
                                    .fill(entry.snapshot.accentColor)
                                    .frame(width: max(6, geo.size.width * CGFloat(prof.count) / CGFloat(maxCount)))
                            }
                        }
                        .frame(height: 8)
                        Text("\(prof.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 28, alignment: .trailing)
                    }
                }
            }
            Spacer(minLength: 0)
            Text("Total: \(entry.snapshot.totalEntries) entries · Best streak \(entry.snapshot.longestStreak)d")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .vjWidgetBackground()
    }
}

struct StorageProfilesWidget: Widget {
    let kind = "StorageProfilesWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: VJTimelineProvider()) { entry in
            StorageProfilesView(entry: entry)
        }
        .configurationDisplayName("Storage & Profiles")
        .description("Total journal footprint and top compression profiles.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 5. Upload & Encoding Status (Medium)

struct UploadStatusView: View {
    let entry: VJEntryTimeline

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Pipeline", systemImage: "arrow.up.arrow.down.circle")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                Text(entry.snapshot.updatedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                statusBox(title: "Uploads", value: "\(entry.snapshot.activeUploads)", icon: "arrow.up.circle.fill", color: .cyan)
                statusBox(title: "Encoding", value: "\(entry.snapshot.activeEncodes)", icon: "gearshape.2.fill", color: entry.snapshot.accentColor)
                statusBox(title: "Total", value: "\(entry.snapshot.totalEntries)", icon: "checkmark.circle.fill", color: .green)
            }
            Spacer(minLength: 0)
        }
        .vjWidgetBackground()
    }

    private func statusBox(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .font(.subheadline)
            Text(value)
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(.white)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct UploadStatusWidget: Widget {
    let kind = "UploadStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: VJTimelineProvider()) { entry in
            UploadStatusView(entry: entry)
        }
        .configurationDisplayName("Upload & Encoding Status")
        .description("Monitor queued uploads and active background encodes.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 6. Random Memory (Small)

struct RandomMemoryView: View {
    let entry: VJEntryTimeline

    var body: some View {
        let item = entry.snapshot.randomEntry ?? entry.snapshot.latestEntry
        Link(destination: URL(string: item.map { "vj://entry/\($0.id)" } ?? "vj://random")!) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "shuffle")
                        .foregroundStyle(entry.snapshot.accentColor)
                    Text("THROWBACK")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(entry.snapshot.accentColor)
                }
                Spacer(minLength: 0)
                Text(item?.title ?? "Tap for random memory")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(item?.timestamp ?? "vj archive")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .vjWidgetBackground()
    }
}

struct RandomMemoryWidget: Widget {
    let kind = "RandomMemoryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: VJTimelineProvider()) { entry in
            RandomMemoryView(entry: entry)
        }
        .configurationDisplayName("Random Memory")
        .description("Jump back to a random entry from your journal.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - 7. Lock Screen Streak (Circular / Inline / Rectangular)

struct LockScreenStreakView: View {
    @Environment(\.widgetFamily) private var family
    let entry: VJEntryTimeline

    private func dayActive(daysAgo: Int) -> Bool {
        let cal = Calendar.current
        let d = cal.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return (entry.snapshot.dailyCounts[fmt.string(from: d)] ?? 0) > 0
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: entry.snapshot.recordedToday ? 1.0 : 0.35) {
                Image(systemName: "flame.fill")
            } currentValueLabel: {
                Text("\(entry.snapshot.currentStreak)")
                    .font(.headline.monospacedDigit())
            }
            .gaugeStyle(.accessoryCircular)
            .containerBackground(for: .widget) { Color.clear }

        case .accessoryInline:
            let status = entry.snapshot.recordedToday ? "✓" : "○"
            Text("vj · \(entry.snapshot.currentStreak)d \(status)")
                .containerBackground(for: .widget) { Color.clear }

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                    Text("vj · \(entry.snapshot.currentStreak)d streak")
                        .font(.headline)
                }
                Text("\(entry.snapshot.totalEntries) entries · \(entry.snapshot.formattedTotalSize)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    ForEach((0..<7).reversed(), id: \.self) { daysAgo in
                        Image(systemName: dayActive(daysAgo: daysAgo) ? "circle.fill" : "circle")
                            .font(.system(size: 7))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }

        default:
            Text("\(entry.snapshot.currentStreak)d")
                .containerBackground(for: .widget) { Color.clear }
        }
    }
}

struct LockScreenStreakWidget: Widget {
    let kind = "LockScreenStreakWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: VJTimelineProvider()) { entry in
            LockScreenStreakView(entry: entry)
        }
        .configurationDisplayName("vj Streak")
        .description("Streak and 7-day activity on your Lock Screen.")
        .supportedFamilies([.accessoryCircular, .accessoryInline, .accessoryRectangular])
    }
}

// MARK: - 8. Lock Screen Quick Record (Circular)

struct LockScreenRecordWidget: Widget {
    let kind = "LockScreenRecordWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: VJTimelineProvider()) { _ in
            Link(destination: URL(string: "vj://record")!) {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "video.fill")
                        .font(.title3)
                }
            }
            .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Quick Record")
        .description("One-tap launch straight into the vj camera.")
        .supportedFamilies([.accessoryCircular])
    }
}

// MARK: - Widget Bundle

@main
struct VJWidgetsBundle: WidgetBundle {
    var body: some Widget {
        StreakQuickRecordWidget()
        ActivityHeatmapWidget()
        LatestMemoryWidget()
        StorageProfilesWidget()
        UploadStatusWidget()
        RandomMemoryWidget()
        LockScreenStreakWidget()
        LockScreenRecordWidget()
        if #available(iOS 18.0, *) {
            RecordControlWidget()
            SyncControlWidget()
            ToggleOSDControlWidget()
            RandomMemoryControlWidget()
        }
    }
}
