import Charts
import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ZStack {
            VJAmbientBackground()

            if let stats = appState.stats {
                ScrollView {
                    VStack(spacing: 16) {
                        Picker("Range", selection: $appState.statsMonths) {
                            Text("3 Months").tag(3)
                            Text("6 Months").tag(6)
                            Text("1 Year").tag(12)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: appState.statsMonths) { _, _ in
                            Task { await appState.refreshAll() }
                        }

                        summaryGrid(stats)
                        activityChart(stats)
                        profileBreakdown(stats)
                    }
                    .padding()
                }
                .refreshable {
                    let work = Task { @MainActor in
                        await appState.refreshAll()
                    }
                    try? await Task.sleep(for: .milliseconds(400))
                    await work.value
                }
            } else {
                ContentUnavailableView(
                    "No Stats Available",
                    systemImage: "chart.bar.xaxis",
                    description: Text("Connect to your vj server to see streaks, storage, and profile usage.")
                )
            }
        }
        .navigationTitle("Stats")
    }

    private func summaryGrid(_ stats: VJStats) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            kpiCard(title: "Entries", value: "\(stats.totalEntries)", icon: "film.stack", tint: GlassPalette.cyanDeck)
            kpiCard(
                title: "Storage",
                value: ByteCountFormatter.string(fromByteCount: Int64(stats.totalBytes), countStyle: .file),
                icon: "internaldrive",
                tint: GlassPalette.vhsYellow
            )
            kpiCard(title: "Current Streak", value: "\(stats.currentStreak)d", icon: "flame.fill", tint: GlassPalette.amberCRT)
            kpiCard(title: "Longest Streak", value: "\(stats.longestStreak)d", icon: "trophy.fill", tint: GlassPalette.phosphorGreen)
        }
    }

    private func kpiCard(title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
            Text(value)
                .font(.title2.bold().monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .liquidGlassCard(cornerRadius: 20)
    }

    private func activityChart(_ stats: VJStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recording Activity")
                .font(.headline)

            if stats.daily.isEmpty {
                Text("No recordings in this range.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Chart(stats.daily) { item in
                    if let d = item.parsedDate {
                        BarMark(
                            x: .value("Date", d, unit: .day),
                            y: .value("Entries", item.count)
                        )
                        .foregroundStyle(GlassPalette.vhsYellow.gradient)
                        .cornerRadius(4)
                    }
                }
                .frame(height: 180)
            }
        }
        .padding()
        .liquidGlassCard(cornerRadius: 22)
    }

    private func profileBreakdown(_ stats: VJStats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("By Profile")
                .font(.headline)

            ForEach(stats.byProfile) { row in
                HStack {
                    Text(row.profile)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(row.count) entries")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(row.sizeBytes), countStyle: .file))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(GlassPalette.vhsYellow)
                        .frame(width: 72, alignment: .trailing)
                }
                .padding(.vertical, 4)
            }
        }
        .padding()
        .liquidGlassCard(cornerRadius: 22)
    }
}
