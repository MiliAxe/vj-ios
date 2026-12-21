import Foundation

@MainActor
final class UploadQueue: ObservableObject {
    @Published private(set) var items: [UploadItem] = []

    private let storeKey = "vj_upload_queue_v1"

    init() {
        load()
    }

    func enqueue(_ item: UploadItem, using client: VJAPIClient) {
        items.insert(item, at: 0)
        persist()
        Task {
            await upload(itemID: item.id, using: client)
        }
    }

    func retry(itemID: UUID, using client: VJAPIClient) {
        Task {
            await upload(itemID: itemID, using: client)
        }
    }

    func remove(itemID: UUID) {
        if let idx = items.firstIndex(where: { $0.id == itemID }) {
            let url = items[idx].fileURL
            if url.path.contains("/Documents/vj_pending/") {
                try? FileManager.default.removeItem(at: url)
            }
            items.remove(at: idx)
            persist()
        }
    }

    func clearCompleted() {
        items.removeAll { $0.status == .completed }
        persist()
    }

    private func upload(itemID: UUID, using client: VJAPIClient) async {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        let item = items[idx]
        guard let url = client.makeURL(path: "/api/inbox") else {
            update(itemID) {
                $0.status = .failed
                $0.errorMessage = "Invalid server URL"
            }
            return
        }

        update(itemID) {
            $0.status = .uploading
            $0.progress = 0.05
            $0.errorMessage = nil
        }

        do {
            let boundary = "VJBoundary-\(UUID().uuidString)"
            var body = Data()

            func appendField(name: String, value: String) {
                guard !value.isEmpty else { return }
                body.append("--\(boundary)\r\n".data(using: .utf8)!)
                body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
                body.append("\(value)\r\n".data(using: .utf8)!)
            }

            appendField(name: "title", value: item.title)
            appendField(name: "tags", value: item.tags)
            appendField(name: "profile", value: item.profile)
            appendField(name: "note", value: item.note)

            let fileData = try Data(contentsOf: item.fileURL)
            let mime = item.filename.lowercased().hasSuffix(".mp4") ? "video/mp4" : "video/quicktime"
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(item.filename)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: \(mime)\r\n\r\n".data(using: .utf8)!)
            body.append(fileData)
            body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

            var req = client.authorizedRequest(url: url, method: "POST")
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

            let (_, resp) = try await URLSession.shared.upload(for: req, from: body)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw VJAPIError.serverError(http.statusCode)
            }

            update(itemID) {
                $0.status = .completed
                $0.progress = 1.0
            }
        } catch {
            update(itemID) {
                $0.status = .failed
                $0.errorMessage = error.localizedDescription
            }
        }
    }

    private func update(_ id: UUID, _ mutate: (inout UploadItem) -> Void) {
        if let idx = items.firstIndex(where: { $0.id == id }) {
            mutate(&items[idx])
            persist()
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let decoded = try? JSONDecoder().decode([UploadItem].self, from: data) else {
            return
        }
        items = decoded
    }
}
