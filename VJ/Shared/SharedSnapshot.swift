import Foundation
import SwiftUI
#if canImport(WidgetKit)
import WidgetKit
#endif

enum VJAppGroup {
    private static func readProvisionedGroups(from mobileprovisionURL: URL) -> [String] {
        guard let raw = try? Data(contentsOf: mobileprovisionURL),
              let startRange = raw.range(of: Data("<plist".utf8)),
              let endRange = raw.range(of: Data("</plist>".utf8), in: startRange.lowerBound..<raw.endIndex) else {
            return []
        }
        let plistData = raw.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return []
        }
        return groups
    }

    static let provisionedGroups: [String] = {
        var found: [String] = []
        if let ownURL = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") {
            found.append(contentsOf: readProvisionedGroups(from: ownURL))
        }
        // Inside an app extension (VJ.app/PlugIns/VJWidgets.appex), also inspect parent VJ.app's profile
        if Bundle.main.bundleURL.pathExtension == "appex" {
            let parentAppURL = Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            let parentProfile = parentAppURL.appendingPathComponent("embedded.mobileprovision")
            for g in readProvisionedGroups(from: parentProfile) where !found.contains(g) {
                found.append(g)
            }
        }
        return found
    }()

    static let id: String = {
        var candidates: [String] = []

        // 1. AltStore / SideStore injected groups
        if let alt = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            candidates.append(contentsOf: alt)
        }

        // 2. Exact & wildcard groups from embedded.mobileprovision (FlareStore / ESign / Feather / Xcode)
        let baseBundleID: String = {
            var bid = Bundle.main.bundleIdentifier ?? "com.miliaxe.vj"
            if bid.hasSuffix(".widgets") {
                bid = String(bid.dropLast(".widgets".count))
            }
            return bid
        }()

        for g in provisionedGroups {
            if g.contains("*") {
                let prefix = g.replacingOccurrences(of: "*", with: "")
                candidates.append(prefix + "vj")
                candidates.append(prefix + baseBundleID)
            } else {
                candidates.append(g)
            }
        }

        // 3. Derived from active bundle ID & default
        candidates.append("group.\(baseBundleID)")
        candidates.append("group.com.miliaxe.vj")

        // Pick the first candidate whose shared container actually exists on-device
        for cand in candidates where !cand.isEmpty {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: cand) != nil {
                return cand
            }
        }
        return candidates.first ?? "group.com.miliaxe.vj"
    }()

    static var isSharedContainerAvailable: Bool {
        containerURL != nil
    }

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
    private static let snapshotFilename = "vj_widget_snapshot_v1.json"

    static func save(_ snapshot: VJWidgetSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            VJAppGroup.defaults.set(data, forKey: snapshotKey)
            VJAppGroup.defaults.synchronize()
            if let fileURL = VJAppGroup.containerURL?.appendingPathComponent(snapshotFilename) {
                try? data.write(to: fileURL, options: .atomic)
            }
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
        // Prefer atomic JSON file in shared App Group container (most reliable across processes)
        if let fileURL = VJAppGroup.containerURL?.appendingPathComponent(snapshotFilename),
           let data = try? Data(contentsOf: fileURL),
           let snap = try? JSONDecoder().decode(VJWidgetSnapshot.self, from: data) {
            return snap
        }
        if let data = VJAppGroup.defaults.data(forKey: snapshotKey),
           let snap = try? JSONDecoder().decode(VJWidgetSnapshot.self, from: data) {
            return snap
        }
        return .empty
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
