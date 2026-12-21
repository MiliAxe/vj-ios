import Foundation

struct UploadItem: Identifiable, Codable {
    enum Status: String, Codable {
        case queued
        case uploading
        case completed
        case failed
    }

    let id: UUID
    let fileURL: URL
    var filename: String
    var title: String
    var tags: String
    var profile: String
    var note: String
    var sizeBytes: Int64
    var progress: Double
    var status: Status
    var errorMessage: String?
    let createdAt: Date

    init(
        fileURL: URL,
        title: String = "",
        tags: String = "",
        profile: String = "terry",
        note: String = ""
    ) {
        self.id = UUID()
        self.fileURL = fileURL
        self.filename = fileURL.lastPathComponent
        self.title = title
        self.tags = tags
        self.profile = profile
        self.note = note
        self.sizeBytes = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int64) ?? 0
        self.progress = 0
        self.status = .queued
        self.errorMessage = nil
        self.createdAt = Date()
    }
}
