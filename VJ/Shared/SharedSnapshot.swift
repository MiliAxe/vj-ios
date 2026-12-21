import Foundation
import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

enum VJAppGroup {
    static let id = "group.com.miliaxe.vj"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: id) ?? .standard
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
}

struct VJProfileSnapshot: Codable, Identifiable, Hashable {
    var id: String { name }
    let name: String
    let count: Int
    let sizeBytes: UInt64
}

struct VJEntrySnapshot: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let timestamp: String
    let profile: String
    let sizeBytes: UInt64
    let isEncrypted: Bool

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file)
    }
}

struct VJWidgetSnapshot: Codable {
    var totalEntries: Int = 0
    var totalBytes: UInt64 = 0
    var currentStreak: Int = 0
    var longestStreak: Int = 0
    var recordedToday: Bool = false
    var dailyCounts: [String: Int] = [:]
    var topProfiles: [VJProfileSnapshot] = []
    var latestEntry: VJEntrySnapshot?
    var randomEntry: VJEntrySnapshot?
    var activeUploads: Int = 0
    var activeEncodes: Int = 0
    var retroOverlayEnabled: Bool = false
    var overlayStyleRaw: String = "vhs_yellow"
    var updatedAt: Date = Date()

    static let empty = VJWidgetSnapshot()

    var formattedTotalSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
    }

    var accentColor: Color {
        switch overlayStyleRaw {
        case "camcorder_white": return .white
        case "green": return Color(red: 0.30, green: 0.95, blue: 0.45)
        case "amber": return Color(red: 1.00, green: 0.62, blue: 0.16)
        case "cyan": return Color(red: 0.22, green: 0.90, blue: 0.95)
        default: return Color(red: 0.98, green: 0.80, blue: 0.28)
        }
    }
}

enum VJSharedStore {
    private static let snapshotKey = "vj_widget_snapshot_v1"
    private static let osdKey = "vj_shared_retro_osd"

    static func save(_ snapshot: VJWidgetSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            VJAppGroup.defaults.set(data, forKey: snapshotKey)
        }
        VJAppGroup.defaults.set(snapshot.retroOverlayEnabled, forKey: osdKey)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
        #endif
    }

    static func load() -> VJWidgetSnapshot {
        guard let data = VJAppGroup.defaults.data(forKey: snapshotKey),
              let snap = try? JSONDecoder().decode(VJWidgetSnapshot.self, from: data) else {
            return .empty
        }
        return snap
    }

    static func setRetroOSD(_ enabled: Bool) {
        VJAppGroup.defaults.set(enabled, forKey: osdKey)
        var snap = load()
        snap.retroOverlayEnabled = enabled
        if let data = try? JSONEncoder().encode(snap) {
            VJAppGroup.defaults.set(data, forKey: snapshotKey)
        }
    }

    static func getRetroOSD() -> Bool {
        if VJAppGroup.defaults.object(forKey: osdKey) != nil {
            return VJAppGroup.defaults.bool(forKey: osdKey)
        }
        return load().retroOverlayEnabled
    }

    static func saveThumbData(_ data: Data, filename: String = "latest_thumb.jpg") {
        guard let url = VJAppGroup.containerURL?.appendingPathComponent(filename) else { return }
        try? data.write(to: url)
    }

    static func loadThumbData(filename: String = "latest_thumb.jpg") -> Data? {
        guard let url = VJAppGroup.containerURL?.appendingPathComponent(filename) else { return nil }
        return try? Data(contentsOf: url)
    }
}
