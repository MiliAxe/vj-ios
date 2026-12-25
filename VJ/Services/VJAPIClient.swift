import Foundation

enum VJAPIError: LocalizedError {
    case invalidURL
    case unauthorized
    case locked
    case serverError(Int)
    case decodingError

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid server URL."
        case .unauthorized: return "Unauthorized. Check API token or passphrase."
        case .locked: return "This entry is GPG-encrypted. Set your passphrase in Settings or unlock it."
        case .serverError(let code): return "Server returned HTTP \(code)."
        case .decodingError: return "Could not decode server response."
        }
    }
}

final class VJAPIClient: Sendable {
    let baseURL: String
    let token: String
    let gpgPassphrase: String

    private let session: URLSession

    init(baseURL: String, token: String = "", gpgPassphrase: String = "") {
        self.baseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        self.token = token
        self.gpgPassphrase = gpgPassphrase
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 600
        self.session = URLSession(configuration: cfg)
    }

    func makeURL(path: String, query: [URLQueryItem] = []) -> URL? {
        guard !baseURL.isEmpty else { return nil }
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        guard var components = URLComponents(string: baseURL + normalized) else { return nil }
        if !query.isEmpty {
            components.queryItems = query
        }
        return components.url
    }

    func authorizedRequest(url: URL, method: String = "GET") -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if !gpgPassphrase.isEmpty {
            req.setValue(gpgPassphrase, forHTTPHeaderField: "X-VJ-Passphrase")
        }
        return req
    }

    func videoStreamURL(for id: String, raw: Bool = false) -> URL? {
        var items: [URLQueryItem] = []
        if !token.isEmpty {
            items.append(URLQueryItem(name: "token", value: token))
        }
        if raw {
            items.append(URLQueryItem(name: "raw", value: "1"))
        }
        return makeURL(path: "/api/entries/\(id)/video", query: items)
    }

    func thumbURL(for id: String) -> URL? {
        var items: [URLQueryItem] = []
        if !token.isEmpty {
            items.append(URLQueryItem(name: "token", value: token))
        }
        return makeURL(path: "/api/entries/\(id)/thumb", query: items)
    }

    func health() async throws -> ServerHealth {
        try await fetchJSON(path: "/api/health")
    }

    func profiles() async throws -> [VJProfile] {
        try await fetchJSON(path: "/api/profiles")
    }

    func entries() async throws -> [VJEntry] {
        try await fetchJSON(path: "/api/entries")
    }

    func entryDetail(id: String) async throws -> VJEntryDetail {
        try await fetchJSON(path: "/api/entries/\(id)")
    }

    func stats(months: Int = 6) async throws -> VJStats {
        try await fetchJSON(path: "/api/stats", query: [URLQueryItem(name: "months", value: String(months))])
    }

    func updateNote(id: String, content: String) async throws {
        guard let url = makeURL(path: "/api/entries/\(id)/note") else { throw VJAPIError.invalidURL }
        var req = authorizedRequest(url: url, method: "PUT")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["content": content])
        let (_, resp) = try await session.data(for: req)
        try validate(resp)
    }

    func updateMeta(id: String, title: String?, tags: [String]?) async throws -> VJEntry {
        guard let url = makeURL(path: "/api/entries/\(id)/meta") else { throw VJAPIError.invalidURL }
        var req = authorizedRequest(url: url, method: "PATCH")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        struct Body: Encodable {
            let title: String?
            let tags: [String]?
        }
        req.httpBody = try JSONEncoder().encode(Body(title: title, tags: tags))
        let (data, resp) = try await session.data(for: req)
        try validate(resp)
        return try JSONDecoder().decode(VJEntry.self, from: data)
    }

    func deleteEntry(id: String) async throws {
        guard let url = makeURL(path: "/api/entries/\(id)") else { throw VJAPIError.invalidURL }
        let req = authorizedRequest(url: url, method: "DELETE")
        let (_, resp) = try await session.data(for: req)
        try validate(resp)
    }

    func fetchThumbnailData(id: String) async throws -> Data {
        guard let url = makeURL(path: "/api/entries/\(id)/thumb") else { throw VJAPIError.invalidURL }
        let req = authorizedRequest(url: url)
        let (data, resp) = try await session.data(for: req)
        try validate(resp)
        return data
    }

    func downloadVideo(id: String, to destination: URL) async throws {
        guard let url = videoStreamURL(for: id) else { throw VJAPIError.invalidURL }
        let req = authorizedRequest(url: url)
        let (tmpURL, resp) = try await session.download(for: req)
        try validate(resp)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: tmpURL, to: destination)
    }

    func uploadInboxFile(
        fileURL: URL,
        title: String,
        tags: String,
        profile: String,
        note: String
    ) async throws {
        guard let url = makeURL(path: "/api/inbox") else { throw VJAPIError.invalidURL }
        let boundary = "VJBoundary-\(UUID().uuidString)"
        var body = Data()

        func appendField(name: String, value: String) {
            guard !value.isEmpty else { return }
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        appendField(name: "title", value: title)
        appendField(name: "tags", value: tags)
        appendField(name: "profile", value: profile)
        appendField(name: "note", value: note)

        let fileData = try Data(contentsOf: fileURL)
        let filename = fileURL.lastPathComponent
        let mime = filename.lowercased().hasSuffix(".mp4") ? "video/mp4" : "video/quicktime"
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mime)\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = authorizedRequest(url: url, method: "POST")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let (_, resp) = try await session.upload(for: req, from: body)
        try validate(resp)
    }

    private func fetchJSON<T: Decodable>(path: String, query: [URLQueryItem] = []) async throws -> T {
        guard let url = makeURL(path: path, query: query) else { throw VJAPIError.invalidURL }
        let req = authorizedRequest(url: url)
        let (data, resp) = try await session.data(for: req)
        try validate(resp)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw VJAPIError.decodingError
        }
    }

    private func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        switch http.statusCode {
        case 200...299: return
        case 401: throw VJAPIError.unauthorized
        case 423: throw VJAPIError.locked
        default: throw VJAPIError.serverError(http.statusCode)
        }
    }
}
