import Foundation

enum LocalSyncState: String, Codable {
    case synced
    case pendingUpload
    case pendingUpdate
}

enum CacheLimitOption: Int, CaseIterable, Identifiable {
    case oneGB = 1
    case twoGB = 2
    case fiveGB = 5
    case unlimited = 0

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .oneGB: return "1 GB"
        case .twoGB: return "2 GB"
        case .fiveGB: return "5 GB"
        case .unlimited: return "Unlimited"
        }
    }

    var maxBytes: UInt64? {
        rawValue == 0 ? nil : UInt64(rawValue) * 1024 * 1024 * 1024
    }
}

struct LocalEntryRecord: Codable, Identifiable {
    var entry: VJEntry
    var note: String
    var syncState: LocalSyncState
    var pinnedOffline: Bool
    var lastAccessedAt: Date
    var pendingMetaDirty: Bool
    var pendingNoteDirty: Bool
    var localOnlyFilename: String?

    var id: String { entry.id }
}

@MainActor
final class LocalLibraryStore: ObservableObject {
    @Published private(set) var records: [LocalEntryRecord] = []

    let rootDir: URL
    let thumbsDir: URL
    let videosDir: URL
    private let manifestURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.rootDir = docs.appendingPathComponent("vj_library", isDirectory: true)
        self.thumbsDir = rootDir.appendingPathComponent("thumbs", isDirectory: true)
        self.videosDir = rootDir.appendingPathComponent("videos", isDirectory: true)
        self.manifestURL = rootDir.appendingPathComponent("manifest.json")

        try? FileManager.default.createDirectory(at: thumbsDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: videosDir, withIntermediateDirectories: true)
        load()
    }

    var entries: [VJEntry] {
        records.map(\.entry).sorted { $0.id > $1.id }
    }

    var pendingSyncCount: Int {
        records.filter { $0.syncState != .synced || $0.pendingMetaDirty || $0.pendingNoteDirty }.count
    }

    func record(for id: String) -> LocalEntryRecord? {
        records.first { $0.id == id }
    }

    func thumbURL(for id: String) -> URL {
        thumbsDir.appendingPathComponent("\(id).jpg")
    }

    func videoURL(for id: String) -> URL {
        videosDir.appendingPathComponent("\(id).mp4")
    }

    func hasLocalVideo(for id: String) -> Bool {
        FileManager.default.fileExists(atPath: videoURL(for: id).path)
    }

    func loadLocalThumb(for id: String) -> Data? {
        try? Data(contentsOf: thumbURL(for: id))
    }

    func saveLocalThumb(_ data: Data, for id: String) {
        try? data.write(to: thumbURL(for: id), options: .atomic)
    }

    func localVideoStorageBytes() -> UInt64 {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: videosDir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        return files.reduce(0) { sum, url in
            let sz = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + UInt64(max(0, sz))
        }
    }

    func addOfflineEntry(
        id: String,
        title: String,
        calendar: String,
        isoDate: String,
        profile: String,
        resolution: String,
        fps: Int,
        tags: [String],
        note: String,
        sizeBytes: UInt64,
        hasThumb: Bool
    ) {
        let entry = VJEntry(
            id: id,
            title: title,
            timestamp: id,
            calendar: calendar,
            isoDate: isoDate,
            profile: profile,
            resolution: resolution,
            fps: fps,
            tags: tags,
            sizeBytes: sizeBytes,
            isEncrypted: false,
            isEncoding: false,
            isEncodingActive: false,
            hasThumb: hasThumb,
            hasNote: !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            notePreview: note.isEmpty ? nil : String(note.prefix(140)),
            imported: false
        )
        let rec = LocalEntryRecord(
            entry: entry,
            note: note,
            syncState: .pendingUpload,
            pinnedOffline: false,
            lastAccessedAt: Date(),
            pendingMetaDirty: false,
            pendingNoteDirty: false,
            localOnlyFilename: "\(id).mp4"
        )
        records.removeAll { $0.id == id }
        records.insert(rec, at: 0)
        persist()
    }

    func mergeRemoteEntries(_ remote: [VJEntry]) {
        var existingByID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        var merged: [LocalEntryRecord] = []

        // Keep unsynced local entries first
        for rec in records where rec.syncState == .pendingUpload {
            merged.append(rec)
        }

        for r in remote {
            if var existing = existingByID[r.id] {
                if !existing.pendingMetaDirty {
                    existing.entry = r
                }
                if existing.syncState == .pendingUpload {
                    existing.syncState = .synced
                }
                merged.append(existing)
                existingByID.removeValue(forKey: r.id)
            } else {
                merged.append(
                    LocalEntryRecord(
                        entry: r,
                        note: "",
                        syncState: .synced,
                        pinnedOffline: false,
                        lastAccessedAt: Date.distantPast,
                        pendingMetaDirty: false,
                        pendingNoteDirty: false,
                        localOnlyFilename: nil
                    )
                )
            }
        }

        merged.sort { $0.id > $1.id }
        records = merged
        persist()
    }

    func markUploaded(localID: String) {
        if let idx = records.firstIndex(where: { $0.id == localID }) {
            records[idx].syncState = .synced
            records[idx].pendingMetaDirty = false
            records[idx].pendingNoteDirty = false
            persist()
        }
    }

    func updateLocalNote(id: String, content: String, markDirty: Bool) {
        if let idx = records.firstIndex(where: { $0.id == id }) {
            records[idx].note = content
            records[idx].pendingNoteDirty = markDirty
            if markDirty && records[idx].syncState == .synced {
                records[idx].syncState = .pendingUpdate
            }
            persist()
        }
    }

    func updateLocalMeta(id: String, title: String, tags: [String], markDirty: Bool) {
        if let idx = records.firstIndex(where: { $0.id == id }) {
            records[idx].entry.title = title
            records[idx].entry.tags = tags
            records[idx].pendingMetaDirty = markDirty
            if markDirty && records[idx].syncState == .synced {
                records[idx].syncState = .pendingUpdate
            }
            persist()
        }
    }

    func clearDirtyFlags(id: String) {
        if let idx = records.firstIndex(where: { $0.id == id }) {
            records[idx].pendingMetaDirty = false
            records[idx].pendingNoteDirty = false
            if records[idx].syncState == .pendingUpdate {
                records[idx].syncState = .synced
            }
            persist()
        }
    }

    func setPinned(id: String, pinned: Bool) {
        if let idx = records.firstIndex(where: { $0.id == id }) {
            records[idx].pinnedOffline = pinned
            records[idx].lastAccessedAt = Date()
            persist()
        }
    }

    func touchAccessed(id: String) {
        if let idx = records.firstIndex(where: { $0.id == id }) {
            records[idx].lastAccessedAt = Date()
            persist()
        }
    }

    func removeLocalVideo(id: String) {
        try? FileManager.default.removeItem(at: videoURL(for: id))
        setPinned(id: id, pinned: false)
    }

    func removeRecord(id: String) {
        records.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: videoURL(for: id))
        try? FileManager.default.removeItem(at: thumbURL(for: id))
        persist()
    }

    func clearSyncedVideoCache() {
        for rec in records where rec.syncState == .synced && !rec.pinnedOffline {
            try? FileManager.default.removeItem(at: videoURL(for: rec.id))
        }
    }

    func enforceCacheLimit(maxBytes: UInt64?) {
        guard let maxBytes else { return }
        var total = localVideoStorageBytes()
        guard total > maxBytes else { return }

        // Evict oldest accessed synced & unpinned videos first
        let candidates = records
            .filter { $0.syncState == .synced && !$0.pinnedOffline && hasLocalVideo(for: $0.id) }
            .sorted { $0.lastAccessedAt < $1.lastAccessedAt }

        for rec in candidates {
            guard total > maxBytes else { break }
            let url = videoURL(for: rec.id)
            let sz = UInt64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            try? FileManager.default.removeItem(at: url)
            total = total > sz ? total - sz : 0
        }
    }

    func computeOfflineStats(months: Int, calendar: String) -> VJStats {
        let entriesList = self.entries
        let totalBytes = entriesList.reduce(0) { $0 + $1.sizeBytes }
        let encrypted = entriesList.filter(\.isEncrypted).count

        var dailyMap: [String: (Int, UInt64)] = [:]
        var profileMap: [String: (Int, UInt64)] = [:]
        var dateStrings = Set<String>()

        for e in entriesList {
            let curP = profileMap[e.profile] ?? (0, 0)
            profileMap[e.profile] = (curP.0 + 1, curP.1 + e.sizeBytes)

            if let iso = e.isoDate {
                dateStrings.insert(iso)
                let curD = dailyMap[iso] ?? (0, 0)
                dailyMap[iso] = (curD.0 + 1, curD.1 + e.sizeBytes)
            }
        }

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"

        // Current streak
        let cal = Calendar.current
        var cursor = cal.startOfDay(for: Date())
        if !dateStrings.contains(fmt.string(from: cursor)) {
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        var currentStreak = 0
        while dateStrings.contains(fmt.string(from: cursor)) {
            currentStreak += 1
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }

        // Longest streak
        let sortedDates = dateStrings.compactMap { fmt.date(from: $0) }.sorted()
        var longestStreak = 0
        var run = 0
        var prev: Date?
        for d in sortedDates {
            if let p = prev, let nextDay = cal.date(byAdding: .day, value: 1, to: p), cal.isDate(d, inSameDayAs: nextDay) {
                run += 1
            } else {
                run = 1
            }
            longestStreak = max(longestStreak, run)
            prev = d
        }

        let cutoff = cal.date(byAdding: .day, value: -(months * 31), to: Date()) ?? Date.distantPast
        let daily: [DailyCount] = dailyMap.compactMap { key, val in
            guard let d = fmt.date(from: key), d >= cutoff else { return nil }
            return DailyCount(date: key, count: val.0, sizeBytes: val.1)
        }.sorted { $0.date < $1.date }

        let byProfile: [ProfileStat] = profileMap.map {
            ProfileStat(profile: $0.key, count: $0.value.0, sizeBytes: $0.value.1)
        }.sorted { $0.count > $1.count }

        return VJStats(
            totalEntries: entriesList.count,
            encryptedEntries: encrypted,
            totalBytes: totalBytes,
            currentStreak: currentStreak,
            longestStreak: longestStreak,
            daily: daily,
            byProfile: byProfile,
            calendar: calendar
        )
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([LocalEntryRecord].self, from: data) else {
            return
        }
        records = decoded
    }
}
