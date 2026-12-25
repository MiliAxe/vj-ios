import Combine
import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var serverURL: String {
        didSet { UserDefaults.standard.set(serverURL, forKey: "vj_server_url") }
    }
    @Published var apiToken: String {
        didSet { KeychainStore.save(apiToken, for: "api_token") }
    }
    @Published var gpgPassphrase: String {
        didSet { KeychainStore.save(gpgPassphrase, for: "gpg_passphrase") }
    }
    @Published var defaultProfile: String {
        didSet { UserDefaults.standard.set(defaultProfile, forKey: "vj_default_profile") }
    }
    @Published var calendarMode: CalendarDisplayMode {
        didSet { UserDefaults.standard.set(calendarMode.rawValue, forKey: "vj_calendar_mode") }
    }
    @Published var retroOverlayEnabled: Bool {
        didSet {
            UserDefaults.standard.set(retroOverlayEnabled, forKey: "vj_retro_overlay")
            VJSharedStore.setRetroOSD(retroOverlayEnabled)
            syncWidgetSnapshot()
        }
    }
    @Published var overlayStyle: RetroOverlayStyle {
        didSet {
            UserDefaults.standard.set(overlayStyle.rawValue, forKey: "vj_overlay_style")
            syncWidgetSnapshot()
        }
    }
    @Published var statsMonths: Int {
        didSet { UserDefaults.standard.set(statsMonths, forKey: "vj_stats_months") }
    }
    @Published var appearanceMode: AppearanceMode {
        didSet { UserDefaults.standard.set(appearanceMode.rawValue, forKey: "vj_appearance_mode") }
    }
    @Published var cacheLimit: CacheLimitOption {
        didSet {
            UserDefaults.standard.set(cacheLimit.rawValue, forKey: "vj_cache_limit")
            localLibrary.enforceCacheLimit(maxBytes: cacheLimit.maxBytes)
        }
    }

    @Published var health: ServerHealth?
    @Published var profiles: [VJProfile] = []
    @Published var entries: [VJEntry] = []
    @Published var stats: VJStats?
    @Published var isConnected = false
    @Published var isLoading = false
    @Published var isCompressing = false
    @Published var lastError: String?
    @Published var requestedTab: VJTab?
    @Published var requestedEntryID: String?
    @Published var requestedRandom = false

    let uploadQueue = UploadQueue()
    let localLibrary = LocalLibraryStore()
    private var queueCancellable: AnyCancellable?
    private var libraryCancellable: AnyCancellable?
    private var encodingPollTask: Task<Void, Never>?

    var apiClient: VJAPIClient {
        VJAPIClient(baseURL: serverURL, token: apiToken, gpgPassphrase: gpgPassphrase)
    }

    var isConfigured: Bool {
        !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init() {
        self.serverURL = UserDefaults.standard.string(forKey: "vj_server_url") ?? ""
        self.apiToken = KeychainStore.load(for: "api_token") ?? ""
        self.gpgPassphrase = KeychainStore.load(for: "gpg_passphrase") ?? ""
        self.defaultProfile = UserDefaults.standard.string(forKey: "vj_default_profile") ?? "terry"
        let calRaw = UserDefaults.standard.string(forKey: "vj_calendar_mode") ?? "jalali"
        self.calendarMode = CalendarDisplayMode(rawValue: calRaw) ?? .jalali
        self.retroOverlayEnabled = UserDefaults.standard.bool(forKey: "vj_retro_overlay")
        let styleRaw = UserDefaults.standard.string(forKey: "vj_overlay_style") ?? "vhs_yellow"
        self.overlayStyle = RetroOverlayStyle(rawValue: styleRaw) ?? .vhsYellow
        let m = UserDefaults.standard.integer(forKey: "vj_stats_months")
        self.statsMonths = m > 0 ? m : 6
        let appRaw = UserDefaults.standard.string(forKey: "vj_appearance_mode") ?? "system"
        self.appearanceMode = AppearanceMode(rawValue: appRaw) ?? .system
        let capRaw = UserDefaults.standard.object(forKey: "vj_cache_limit") as? Int ?? 2
        self.cacheLimit = CacheLimitOption(rawValue: capRaw) ?? .twoGB

        self.entries = localLibrary.entries
        self.stats = localLibrary.computeOfflineStats(months: statsMonths, calendar: calendarMode.rawValue)

        self.queueCancellable = uploadQueue.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        self.libraryCancellable = localLibrary.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    func applyPairingPayload(_ payload: String) -> Bool {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("vj://pair"), let comps = URLComponents(string: trimmed) {
            let items = comps.queryItems ?? []
            if let urlVal = items.first(where: { $0.name == "url" })?.value {
                serverURL = urlVal
            }
            if let tokVal = items.first(where: { $0.name == "token" })?.value {
                apiToken = tokVal
            }
            Task { await refreshAll() }
            return true
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            serverURL = trimmed
            Task { await refreshAll() }
            return true
        }
        return false
    }

    func refreshAll() async {
        // Always keep offline mirror & stats fresh even when server isn't configured or unreachable
        entries = localLibrary.entries
        if stats == nil {
            stats = localLibrary.computeOfflineStats(months: statsMonths, calendar: calendarMode.rawValue)
        }

        guard isConfigured else {
            isConnected = false
            syncWidgetSnapshot()
            return
        }
        isLoading = true
        lastError = nil
        defer { isLoading = false }

        let client = apiClient
        do {
            let h = try await client.health()
            self.health = h
            self.isConnected = true

            // 1. Push any offline-recorded entries & dirty note/meta edits
            await pushPendingLocalChanges(using: client)

            // 2. Pull remote profiles, entries, and stats
            async let p = client.profiles()
            async let e = client.entries()
            async let s = client.stats(months: statsMonths)
            self.profiles = try await p
            let remoteEntries = try await e
            localLibrary.mergeRemoteEntries(remoteEntries)
            self.entries = localLibrary.entries
            self.stats = try await s

            localLibrary.enforceCacheLimit(maxBytes: cacheLimit.maxBytes)
            syncWidgetSnapshot()
            scheduleEncodingPollIfNeeded()

            if let first = self.entries.first, first.hasThumb {
                if let cached = localLibrary.loadLocalThumb(for: first.id) {
                    VJSharedStore.saveThumbData(cached, filename: "latest_thumb.jpg")
                    syncWidgetSnapshot()
                } else if let data = try? await client.fetchThumbnailData(id: first.id) {
                    localLibrary.saveLocalThumb(data, for: first.id)
                    VJSharedStore.saveThumbData(data, filename: "latest_thumb.jpg")
                    syncWidgetSnapshot()
                }
            }
        } catch is CancellationError {
            return
        } catch let urlError as URLError where urlError.code == .cancelled {
            return
        } catch {
            self.isConnected = false
            self.lastError = error.localizedDescription
            self.entries = localLibrary.entries
            self.stats = localLibrary.computeOfflineStats(months: statsMonths, calendar: calendarMode.rawValue)
            syncWidgetSnapshot()
        }
    }

    private func pushPendingLocalChanges(using client: VJAPIClient) async {
        let pendingUploads = localLibrary.records.filter { $0.syncState == .pendingUpload }
        for rec in pendingUploads {
            let fileURL = localLibrary.videoURL(for: rec.id)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            do {
                try await client.uploadInboxFile(
                    fileURL: fileURL,
                    title: rec.entry.title,
                    tags: rec.entry.tags.joined(separator: ","),
                    profile: rec.entry.profile,
                    note: rec.note
                )
                localLibrary.markUploaded(localID: rec.id)
            } catch {
                // Keep queued for next sync
            }
        }

        let dirtyUpdates = localLibrary.records.filter { $0.syncState == .pendingUpdate }
        for rec in dirtyUpdates {
            var ok = true
            if rec.pendingNoteDirty {
                if (try? await client.updateNote(id: rec.id, content: rec.note)) == nil {
                    ok = false
                }
            }
            if rec.pendingMetaDirty {
                if (try? await client.updateMeta(id: rec.id, title: rec.entry.title, tags: rec.entry.tags)) == nil {
                    ok = false
                }
            }
            if ok {
                localLibrary.clearDirtyFlags(id: rec.id)
            }
        }
    }

    func saveRecordedClipLocally(
        rawURL: URL,
        title: String,
        tags: String,
        profile: String,
        note: String
    ) async {
        isCompressing = true
        defer { isCompressing = false }

        let now = Date()
        let idFmt = DateFormatter()
        idFmt.locale = Locale(identifier: "en_US_POSIX")
        idFmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let entryID = idFmt.string(from: now)

        let isoFmt = DateFormatter()
        isoFmt.locale = Locale(identifier: "en_US_POSIX")
        isoFmt.dateFormat = "yyyy-MM-dd"
        let isoDate = isoFmt.string(from: now)

        let outURL = localLibrary.videoURL(for: entryID)
        var resStr = "640x480"
        var fpsVal = 15

        do {
            let info = try await HEVCCompressor.compress(inputURL: rawURL, outputURL: outURL, profileName: profile)
            resStr = "\(info.width)x\(info.height)"
            fpsVal = info.fps
            try? FileManager.default.removeItem(at: rawURL)
        } catch {
            // Fallback: copy raw clip if HEVC compression fails on an exotic import
            try? FileManager.default.removeItem(at: outURL)
            try? FileManager.default.moveItem(at: rawURL, to: outURL)
        }

        let sizeBytes = UInt64((try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? Int64) ?? 0)
        var hasThumb = false
        if let thumbData = await HEVCCompressor.generateThumbnail(for: outURL) {
            localLibrary.saveLocalThumb(thumbData, for: entryID)
            VJSharedStore.saveThumbData(thumbData, filename: "latest_thumb.jpg")
            hasThumb = true
        }

        let parsedTags = tags
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Entry \(entryID)"
            : title.trimmingCharacters(in: .whitespacesAndNewlines)

        localLibrary.addOfflineEntry(
            id: entryID,
            title: finalTitle,
            calendar: calendarMode.rawValue,
            isoDate: isoDate,
            profile: profile,
            resolution: resStr,
            fps: fpsVal,
            tags: parsedTags,
            note: note,
            sizeBytes: sizeBytes,
            hasThumb: hasThumb
        )

        entries = localLibrary.entries
        stats = localLibrary.computeOfflineStats(months: statsMonths, calendar: calendarMode.rawValue)
        syncWidgetSnapshot()

        if isConfigured {
            Task { await refreshAll() }
        }
    }

    private func scheduleEncodingPollIfNeeded() {
        let hasActiveEncode = entries.contains { $0.isEncoding }
        guard hasActiveEncode, isConnected else {
            encodingPollTask?.cancel()
            encodingPollTask = nil
            return
        }
        guard encodingPollTask == nil else { return }
        encodingPollTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { break }
                if !self.entries.contains(where: \.isEncoding) || !self.isConnected {
                    break
                }
                await self.refreshAll()
            }
            self?.encodingPollTask = nil
        }
    }

    func pinEntryOffline(id: String) async {
        guard !localLibrary.hasLocalVideo(for: id) else {
            localLibrary.setPinned(id: id, pinned: true)
            return
        }
        do {
            try await apiClient.downloadVideo(id: id, to: localLibrary.videoURL(for: id))
            localLibrary.setPinned(id: id, pinned: true)
            localLibrary.enforceCacheLimit(maxBytes: cacheLimit.maxBytes)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func saveNote(id: String, content: String) async {
        localLibrary.updateLocalNote(id: id, content: content, markDirty: true)
        guard isConfigured else { return }
        if (try? await apiClient.updateNote(id: id, content: content)) != nil {
            localLibrary.clearDirtyFlags(id: id)
        }
    }

    func saveMeta(id: String, title: String, tags: [String]) async {
        localLibrary.updateLocalMeta(id: id, title: title, tags: tags, markDirty: true)
        entries = localLibrary.entries
        guard isConfigured else { return }
        if (try? await apiClient.updateMeta(id: id, title: title, tags: tags)) != nil {
            localLibrary.clearDirtyFlags(id: id)
        }
    }

    func deleteEntry(id: String) async {
        let isLocalOnly = localLibrary.record(for: id)?.syncState == .pendingUpload
        if !isLocalOnly && isConfigured {
            try? await apiClient.deleteEntry(id: id)
        }
        localLibrary.removeRecord(id: id)
        entries = localLibrary.entries
        stats = localLibrary.computeOfflineStats(months: statsMonths, calendar: calendarMode.rawValue)
        syncWidgetSnapshot()
    }

    func enqueueUpload(url: URL, title: String, tags: String, profile: String, note: String) {
        let item = UploadItem(fileURL: url, title: title, tags: tags, profile: profile, note: note)
        uploadQueue.enqueue(item, using: apiClient)
        syncWidgetSnapshot()
    }

    func syncFromSharedStore() {
        let sharedOSD = VJSharedStore.getRetroOSD()
        if sharedOSD != retroOverlayEnabled {
            retroOverlayEnabled = sharedOSD
        }
        if let link = VJAppGroup.defaults.string(forKey: "vj_pending_deeplink") {
            VJAppGroup.defaults.removeObject(forKey: "vj_pending_deeplink")
            if let url = URL(string: link) {
                handleDeepLink(url)
            }
        }
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme == "vj" else { return }
        switch url.host {
        case "record":
            requestedTab = .record
        case "sync":
            Task { await refreshAll() }
        case "random":
            requestedTab = .timeline
            requestedRandom = true
        case "timeline":
            requestedTab = .timeline
        case "entry":
            let id = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !id.isEmpty {
                requestedTab = .timeline
                requestedEntryID = id
            }
        case "pair":
            _ = applyPairingPayload(url.absoluteString)
        default:
            break
        }
    }

    func syncWidgetSnapshot() {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        let todayKey = fmt.string(from: Date())

        var dailyMap: [String: Int] = [:]
        if let daily = stats?.daily {
            for item in daily {
                dailyMap[item.date] = item.count
            }
        }

        let topProfs = (stats?.byProfile ?? []).prefix(4).map {
            VJProfileSnapshot(name: $0.profile, count: $0.count, sizeBytes: $0.sizeBytes)
        }

        let latest = entries.first.map {
            VJEntrySnapshot(
                id: $0.id,
                title: $0.title,
                timestamp: $0.timestamp,
                profile: $0.profile,
                sizeBytes: $0.sizeBytes,
                isEncrypted: $0.isEncrypted
            )
        }
        let randomPick = entries.randomElement().map {
            VJEntrySnapshot(
                id: $0.id,
                title: $0.title,
                timestamp: $0.timestamp,
                profile: $0.profile,
                sizeBytes: $0.sizeBytes,
                isEncrypted: $0.isEncrypted
            )
        }

        let snap = VJWidgetSnapshot(
            totalEntries: stats?.totalEntries ?? entries.count,
            totalBytes: stats?.totalBytes ?? entries.reduce(0) { $0 + $1.sizeBytes },
            currentStreak: stats?.currentStreak ?? 0,
            longestStreak: stats?.longestStreak ?? 0,
            recordedToday: (dailyMap[todayKey] ?? 0) > 0,
            dailyCounts: dailyMap,
            topProfiles: topProfs,
            latestEntry: latest,
            randomEntry: randomPick,
            activeUploads: uploadQueue.items.filter { $0.status == .queued || $0.status == .uploading }.count,
            activeEncodes: entries.filter(\.isEncoding).count,
            retroOverlayEnabled: retroOverlayEnabled,
            overlayStyleRaw: overlayStyle.rawValue,
            updatedAt: Date()
        )
        VJSharedStore.save(snap)
    }
}
