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

    @Published var health: ServerHealth?
    @Published var profiles: [VJProfile] = []
    @Published var entries: [VJEntry] = []
    @Published var stats: VJStats?
    @Published var isConnected = false
    @Published var isLoading = false
    @Published var lastError: String?
    @Published var requestedTab: VJTab?
    @Published var requestedEntryID: String?
    @Published var requestedRandom = false

    let uploadQueue = UploadQueue()
    private var queueCancellable: AnyCancellable?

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

        self.queueCancellable = uploadQueue.objectWillChange.sink { [weak self] _ in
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
        guard isConfigured else {
            isConnected = false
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
            async let p = client.profiles()
            async let e = client.entries()
            async let s = client.stats(months: statsMonths)
            self.profiles = try await p
            self.entries = try await e
            self.stats = try await s
            syncWidgetSnapshot()
            if let first = self.entries.first, first.hasThumb,
               let data = try? await client.fetchThumbnailData(id: first.id) {
                VJSharedStore.saveThumbData(data, filename: "latest_thumb.jpg")
                syncWidgetSnapshot()
            }
        } catch is CancellationError {
            return
        } catch let urlError as URLError where urlError.code == .cancelled {
            return
        } catch {
            self.isConnected = false
            self.lastError = error.localizedDescription
        }
    }

    func deleteEntry(id: String) async {
        do {
            try await apiClient.deleteEntry(id: id)
            entries.removeAll { $0.id == id }
        } catch {
            lastError = error.localizedDescription
        }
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
