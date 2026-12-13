import Foundation

enum APIError: LocalizedError {
    case badPayload
    case http(Int, String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .badPayload: "返回数据格式不正确"
        case .http(_, let message): message
        case .network(let message): message
        }
    }

    /// What the task list shows when the request itself failed.
    var userMessage: String {
        switch self {
        case .network:
            "无法连接后端"
        case .http:
            errorDescription ?? "请求失败"
        case .badPayload:
            errorDescription ?? "返回数据格式不正确"
        }
    }
}

/// The HTTP surface of the Rust backend, one call per endpoint.
struct APIClient: Sendable {
    static let productionURL = "http://192.210.235.115:8080"

    var baseURL: String
    var token: String

    static let shared = APIClient(
        baseURL: BuildConfig.backendURL,
        token: BuildConfig.apiToken
    )

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 12
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    private static let analysisSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 300
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    var isConfigured: Bool { !token.trimmingCharacters(in: .whitespaces).isEmpty }

    func url(_ path: String, query: [String: String] = [:]) -> URL? {
        var base = baseURL
        while base.hasSuffix("/") { base.removeLast() }
        guard var components = URLComponents(string: base + path) else { return nil }
        if !query.isEmpty {
            components.queryItems = query
                .filter { !$0.value.isEmpty }
                .sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return components.url
    }

    // MARK: - Reads

    func health() async throws -> HealthStatus {
        try await decode(HealthStatus.self, from: request("GET", "/health"))
    }

    func listItems(query: String = "", category: String = "", platform: String = "",
                   status: String = "active", sort: String = "newest") async throws -> [LinkItem] {
        var params = ["status": status, "sort": sort, "fields": "summary"]
        if !query.isEmpty { params["query"] = query }
        if !category.isEmpty { params["category"] = category }
        if !platform.isEmpty { params["platform"] = platform }
        let data = try await request("GET", "/api/items", query: params)
        return try Self.decodeList(LinkItem.self, data)
    }

    func item(id: String) async throws -> LinkItem {
        try await decode(LinkItem.self, from: request("GET", "/api/items/\(id.addingPercentEncodingForPath)"))
    }

    func stats(status: String = "active") async throws -> CollectionStats {
        try await decode(CollectionStats.self, from: request("GET", "/api/stats", query: ["status": status]))
    }

    func digest() async throws -> CollectionDigest {
        try await decode(CollectionDigest.self, from: request("GET", "/api/digest"))
    }

    func checkAnalyzer() async throws -> AnalyzerStatus {
        try await decode(AnalyzerStatus.self, from: request("POST", "/api/analyzer/check"))
    }

    func exportJSON() async throws -> String {
        let data = try await request("GET", "/api/export/json")
        return String(decoding: data, as: UTF8.self)
    }

    func exportMarkdown() async throws -> String {
        let data = try await request("GET", "/api/export/markdown")
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Writes

    func analyzeLinks(sharedText: String, sourceApp: String?, jobID: String) async throws -> [LinkItem] {
        var body: [String: Any] = ["shared_text": sharedText, "job_id": jobID]
        if let sourceApp { body["source_app"] = sourceApp }
        let data = try await request(
            "POST", "/api/links/analyze-many",
            json: body, session: Self.analysisSession
        )
        return try Self.decodeList(LinkItem.self, data)
    }

    func refreshCover(id: String) async throws -> LinkItem {
        try await decode(LinkItem.self, from: request("POST", "/api/items/\(id.addingPercentEncodingForPath)/cover/refresh", json: ["force": true]))
    }

    func captureArchive(id: String) async throws -> LinkItem {
        try await decode(LinkItem.self, from: request("POST", "/api/items/\(id.addingPercentEncodingForPath)/archive", session: Self.analysisSession))
    }

    func refreshContent(id: String, force: Bool = true) async throws -> LinkItem {
        try await decode(LinkItem.self, from: request("POST", "/api/items/\(id.addingPercentEncodingForPath)/refresh", query: force ? ["force": "true"] : [:], session: Self.analysisSession))
    }

    func reanalyze(id: String) async throws -> LinkItem {
        try await decode(LinkItem.self, from: request("POST", "/api/items/\(id.addingPercentEncodingForPath)/reanalyze", session: Self.analysisSession))
    }

    func updateStatus(id: String, status: String) async throws -> LinkItem {
        try await decode(LinkItem.self, from: request("PATCH", "/api/items/\(id.addingPercentEncodingForPath)/status", json: ["status": status]))
    }

    /// Records that the detail page was opened; returns the updated item.
    func markOpened(id: String) async throws -> LinkItem {
        try await decode(LinkItem.self, from: request("POST", "/api/items/\(id.addingPercentEncodingForPath)/opened"))
    }

    func updateItem(id: String, category: String, keywords: [String], notes: String) async throws -> LinkItem {
        try await decode(LinkItem.self, from: request(
            "PATCH", "/api/items/\(id.addingPercentEncodingForPath)",
            json: ["category": category, "keywords": keywords, "notes": notes]
        ))
    }

    func deleteItem(id: String) async throws {
        _ = try await request("DELETE", "/api/items/\(id.addingPercentEncodingForPath)")
    }

    func importJSON(_ raw: String) async throws -> JSONImportResult {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              JSONSerialization.isValidJSONObject(object)
        else {
            throw APIError.network("JSON 备份必须是对象")
        }
        let body = try await request("POST", "/api/import/json", rawBody: data)
        return try JSONValue.decode(JSONImportResult.self, from: body)
    }

    // MARK: - Live progress

    /// Server-sent events from `/api/jobs/stream`, reconnecting with a backoff
    /// until the consumer stops.
    func progressEvents() -> AsyncStream<AnalysisProgressEvent> {
        AsyncStream { continuation in
            let task = Task {
                var backoff: UInt64 = 1
                while !Task.isCancelled {
                    do {
                        try await streamProgress(continuation: continuation)
                        backoff = 1
                    } catch {
                        if Task.isCancelled { break }
                    }
                    if Task.isCancelled { break }
                    try? await Task.sleep(for: .seconds(backoff))
                    backoff = min(backoff * 2, 16)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func streamProgress(continuation: AsyncStream<AnalysisProgressEvent>.Continuation) async throws {
        guard let url = url("/api/jobs/stream") else { throw APIError.badPayload }
        var request = URLRequest(url: url)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.timeoutInterval = 60
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (bytes, response) = try await Self.session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw APIError.http((response as? HTTPURLResponse)?.statusCode ?? 0, "进度流不可用")
        }
        var data = ""
        for try await line in bytes.lines {
            if line.isEmpty {
                if let event = Self.parseEvent(data) {
                    continuation.yield(event)
                }
                data = ""
            } else if line.hasPrefix("data:") {
                if !data.isEmpty { data += "\n" }
                data += line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            }
        }
    }

    static func parseEvent(_ data: String) -> AnalysisProgressEvent? {
        guard let raw = data.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: raw) as? [String: Any]
        else { return nil }
        return AnalysisProgressEvent(
            jobID: object["job_id"] as? String ?? "",
            index: object["index"] as? Int ?? 0,
            url: object["url"] as? String ?? "",
            state: AnalysisTaskState(rawValue: object["state"] as? String ?? "") ?? .running,
            label: object["label"] as? String ?? "",
            progress: (object["progress"] as? NSNumber)?.doubleValue ?? 0,
            title: (object["title"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            itemID: object["item_id"] as? String,
            error: object["error"] as? String
        )
    }

    // MARK: - Plumbing

    private var headers: [String: String] {
        var values = ["Accept": "application/json"]
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            values["Authorization"] = "Bearer \(trimmed)"
        }
        return values
    }

    private func request(
        _ method: String,
        _ path: String,
        query: [String: String] = [:],
        json: [String: Any]? = nil,
        rawBody: Data? = nil,
        session: URLSession = Self.session
    ) async throws -> Data {
        guard let url = url(path, query: query) else { throw APIError.badPayload }
        var request = URLRequest(url: url)
        request.httpMethod = method
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        } else if let rawBody {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = rawBody
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw APIError.network(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = (try? JSONValue.object(data))?["error"] as? String ?? "HTTP \(http.statusCode)"
            throw APIError.http(http.statusCode, message)
        }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONValue.decode(type, from: data)
        } catch {
            throw APIError.badPayload
        }
    }

    private static func decodeList<T: Decodable>(_ type: T.Type, _ data: Data) throws -> [T] {
        do {
            return try JSONValue.decode([T].self, from: data)
        } catch {
            throw APIError.badPayload
        }
    }
}

extension String {
    var addingPercentEncodingForPath: String {
        addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? self
    }
}