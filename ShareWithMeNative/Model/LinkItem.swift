import Foundation

/// Mirrors the backend's `LinkItem`. Every field is optional-decoded so a
/// backend that grows new fields or omits slim ones never breaks the app.
struct LinkItem: Identifiable, Hashable, Sendable {
    var id: String
    var sourceURL: String
    var finalURL: String
    var sourceApp: String?
    var platform: String
    var title: String
    var summaryDescription: String
    var author: String?
    var imageURL: String?
    var remoteImageURL: String?
    var contentText: String
    var sharedText: String
    var sourceID: String?
    var publishedAt: Date?
    var summary: String
    var category: String
    var keywords: [String]
    var entities: [String]
    var sentiment: String
    var contentType: String
    var importanceScore: Int
    var notes: String
    var analysisPending: Bool
    var status: String
    var createdAt: Date
    var updatedAt: Date
    var archive: ArchiveSnapshot?

    var isFavorite: Bool { status == "favorite" }
    var isArchived: Bool { status == "archived" }

    /// The host shown under a card's title.
    var host: String {
        URL(string: finalURL.isEmpty ? sourceURL : finalURL)?.host ?? ""
    }
}

struct ArchiveSnapshot: Hashable, Sendable, Decodable {
    var imageURL: String?
    var title: String?
    var capturedAt: Date?
}

struct DiskUsage: Hashable, Sendable, Decodable {
    var count: Int?
    var bytes: Int?
}

struct CollectionStats: Hashable, Sendable, Decodable {
    var total: Int?
    var favoriteCount: Int?
    var archivedCount: Int?
    var categories: [CategoryCount]?
    var platforms: [PlatformCount]?
    var diskUsage: DiskUsage?
}

struct CategoryCount: Hashable, Sendable, Decodable {
    var name: String
    var count: Int
}

struct PlatformCount: Hashable, Sendable, Decodable {
    var platform: String
    var count: Int
}

struct CollectionDigest: Hashable, Sendable, Decodable {
    var focusSummary: String?
    var recentItems: [RecentDigestItem]?
    var cleanupSuggestions: [String]?
    var categoryMix: [CategoryCount]?
}

struct RecentDigestItem: Hashable, Sendable, Decodable {
    var id: String?
    var title: String?
    var category: String?
    var summary: String?
    var createdAt: Date?
}

struct AnalyzerStatus: Hashable, Sendable, Decodable {
    var deepseekConfigured: Bool?
    var provider: String?
    var model: String?
    var message: String?
}

struct HealthStatus: Hashable, Sendable, Decodable {
    var status: String?
    var deepseekConfigured: Bool?
}

struct JSONImportResult: Hashable, Sendable, Decodable {
    var importedCount: Int?
    var createdCount: Int?
    var mergedCount: Int?
    var totalCount: Int?
}

/// What the server says about one link's progress (`/api/jobs/stream`).
struct AnalysisProgressEvent: Sendable {
    var jobID: String
    var index: Int
    var url: String
    var state: AnalysisTaskState
    var label: String
    var progress: Double
    var title: String?
    var itemID: String?
    var error: String?
}

enum AnalysisTaskState: String, Sendable {
    case running, done, failed
}

// MARK: - Lenient decoding

enum JSONValue {
    /// A private decoder so this helper never gets logged with user context.
    private static let decoder = JSONDecoder()

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decoder.decode(type, from: data)
    }

    static func object(_ data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.badPayload
        }
        return object
    }
}

extension KeyedDecodingContainer {
    func lenientString(_ key: Key) -> String? {
        if let value = try? decodeIfPresent(String.self, forKey: key) { return value }
        return nil
    }

    /// The backend writes dates either as ISO with fractional seconds or as
    /// plain ISO; accept both, plus anything already numeric.
    func lenientDate(_ key: Key) -> Date? {
        guard let raw = try? decodeIfPresent(String.self, forKey: key) else {
            return nil
        }
        return ISO8601.date(from: raw)
    }

    func lenientDate(_ key: Key, default fallback: Date) -> Date {
        lenientDate(key) ?? fallback
    }

    func lenientInt(_ key: Key) -> Int? {
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return Int(value) }
        return nil
    }
}

enum ISO8601 {
    private static let withFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func date(from string: String) -> Date? {
        withFraction.date(from: string) ?? plain.date(from: string)
    }
}

// MARK: - LinkItem decoding

extension LinkItem: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: AnyCodingKey.self)
        let now = Date()
        func key(_ name: String) -> AnyCodingKey { AnyCodingKey(name) }
        id = container.lenientString(key("id")) ?? UUID().uuidString
        sourceURL = container.lenientString(key("source_url")) ?? ""
        finalURL = container.lenientString(key("final_url")) ?? sourceURL
        sourceApp = container.lenientString(key("source_app"))
        platform = container.lenientString(key("platform")) ?? "web"
        title = container.lenientString(key("title")) ?? ""
        summaryDescription = container.lenientString(key("description")) ?? ""
        author = container.lenientString(key("author"))
        imageURL = container.lenientString(key("image_url"))
        remoteImageURL = container.lenientString(key("remote_image_url"))
        contentText = container.lenientString(key("content_text")) ?? ""
        sharedText = container.lenientString(key("shared_text")) ?? ""
        sourceID = container.lenientString(key("source_id"))
        publishedAt = container.lenientDate(key("published_at"))
        summary = container.lenientString(key("summary")) ?? ""
        category = container.lenientString(key("category")) ?? ""
        keywords = (try? container.decodeIfPresent([String].self, forKey: key("keywords"))) ?? []
        entities = (try? container.decodeIfPresent([String].self, forKey: key("entities"))) ?? []
        sentiment = container.lenientString(key("sentiment")) ?? "neutral"
        contentType = container.lenientString(key("content_type")) ?? "note"
        importanceScore = container.lenientInt(key("importance_score")) ?? 50
        notes = container.lenientString(key("notes")) ?? ""
        analysisPending = (try? container.decodeIfPresent(Bool.self, forKey: key("analysis_pending"))) ?? false
        status = container.lenientString(key("status")) ?? "active"
        createdAt = container.lenientDate(key("created_at"), default: now)
        updatedAt = container.lenientDate(key("updated_at"), default: createdAt)
        archive = try? container.decodeIfPresent(ArchiveSnapshot.self, forKey: key("archive"))
    }
}

struct AnyCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(_ string: String) {
        stringValue = string
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}