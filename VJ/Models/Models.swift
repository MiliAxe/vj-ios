import Foundation

struct ServerHealth: Codable {
    let status: String
    let version: String
    let calendar: String
    let defaultProfile: String
    let authRequired: Bool
    let autoEncrypt: Bool

    enum CodingKeys: String, CodingKey {
        case status, version, calendar
        case defaultProfile = "default_profile"
        case authRequired = "auth_required"
        case autoEncrypt = "auto_encrypt"
    }
}

struct VJProfile: Codable, Identifiable, Hashable {
    var id: String { name }
    let name: String
    let resolution: String
    let fps: Int
    let vcodec: String
    let vpreset: Int
    let vcrf: Int
    let acodec: String
    let achannels: Int
    let abitrate: String
    let est10m: String?
    let est1h: String?
    let builtin: Bool

    enum CodingKeys: String, CodingKey {
        case name, resolution, fps, vcodec, vpreset, vcrf, acodec, achannels, abitrate, builtin
        case est10m = "est_10m"
        case est1h = "est_1h"
    }
}

struct VJEntry: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    let timestamp: String
    let calendar: String
    let isoDate: String?
    let profile: String
    let resolution: String?
    let fps: Int?
    var tags: [String]
    let sizeBytes: UInt64
    let isEncrypted: Bool
    let isEncoding: Bool
    let isEncodingActive: Bool
    let hasThumb: Bool
    let hasNote: Bool
    let notePreview: String?
    let imported: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, timestamp, calendar, profile, resolution, fps, tags, imported
        case isoDate = "iso_date"
        case sizeBytes = "size_bytes"
        case isEncrypted = "is_encrypted"
        case isEncoding = "is_encoding"
        case isEncodingActive = "is_encoding_active"
        case hasThumb = "has_thumb"
        case hasNote = "has_note"
        case notePreview = "note_preview"
    }

    var formattedSize: String {
        if isEncoding {
            return isEncodingActive ? "Encoding…" : "Stalled"
        }
        return ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file)
    }

    var parsedDate: Date? {
        guard let isoDate else { return nil }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.date(from: isoDate)
    }
}

struct VJEntryDetail: Codable {
    let entry: VJEntry
    let note: String
    let locked: Bool
}

struct DailyCount: Codable, Identifiable {
    var id: String { date }
    let date: String
    let count: Int
    let sizeBytes: UInt64

    enum CodingKeys: String, CodingKey {
        case date, count
        case sizeBytes = "size_bytes"
    }

    var parsedDate: Date? {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.date(from: date)
    }
}

struct ProfileStat: Codable, Identifiable {
    var id: String { profile }
    let profile: String
    let count: Int
    let sizeBytes: UInt64

    enum CodingKeys: String, CodingKey {
        case profile, count
        case sizeBytes = "size_bytes"
    }
}

struct VJStats: Codable {
    let totalEntries: Int
    let encryptedEntries: Int
    let totalBytes: UInt64
    let currentStreak: Int
    let longestStreak: Int
    let daily: [DailyCount]
    let byProfile: [ProfileStat]
    let calendar: String

    enum CodingKeys: String, CodingKey {
        case daily, calendar
        case totalEntries = "total_entries"
        case encryptedEntries = "encrypted_entries"
        case totalBytes = "total_bytes"
        case currentStreak = "current_streak"
        case longestStreak = "longest_streak"
        case byProfile = "by_profile"
    }
}

enum RetroOverlayStyle: String, CaseIterable, Identifiable {
    case vhsYellow = "vhs_yellow"
    case camcorderWhite = "camcorder_white"
    case green
    case amber
    case cyan

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vhsYellow: return "VHS Yellow"
        case .camcorderWhite: return "Camcorder White"
        case .green: return "Phosphor Green"
        case .amber: return "Amber CRT"
        case .cyan: return "Cyan Deck"
        }
    }

    var alternateIconName: String? {
        switch self {
        case .vhsYellow: return nil
        case .camcorderWhite: return "AppIcon-White"
        case .green: return "AppIcon-Green"
        case .amber: return "AppIcon-Amber"
        case .cyan: return "AppIcon-Cyan"
        }
    }
}

enum CalendarDisplayMode: String, CaseIterable, Identifiable {
    case jalali
    case gregorian

    var id: String { rawValue }
    var label: String { self == .jalali ? "Jalali (Solar Hijri)" : "Gregorian" }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}
