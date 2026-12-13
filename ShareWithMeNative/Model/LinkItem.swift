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
    var media: [MediaAsset]
    var blocks: [ContentBlock]
    var sourceFacts: [SourceFact]
    var extractionStatus: String?
    /// When the detail page was last opened; nil means never read.
    var openedAt: Date?

    var isFavorite: Bool { status == "favorite" }
    var isArchived: Bool { status == "archived" }

    /// The host shown under a card's title.
    var host: String {
        URL(string: finalURL.isEmpty ? sourceURL : finalURL)?.host ?? ""
    }
}

struct ArchiveSnapshot: Hashable, Sendable {
    /// Server path (`/media/snapshot-…jpg`).
    var url: String
    var width: Int?
    var height: Int?
    var sourceURL: String?
    var capturedAt: Date?
}

/// One block of the extracted article: what the Flutter client rendered with
/// its own widgets.
struct ContentBlock: Hashable, Sendable, Decodable {
    enum Kind: String {
        case paragraph, heading, quote, code, image, caption, listItem = "list-item"
    }

    var kind: Kind
    var text: String
    var level: Int?
    var url: String?
    var alt: String?
    var items: [String]

    init(kind: Kind, text: String, level: Int?, url: String?, alt: String?, items: [String]) {
        self.kind = kind
        self.text = text
        self.level = level
        self.url = url
        self.alt = alt
        self.items = items
    }

    private enum CodingKeys: String, CodingKey { case kind, text, level, url, alt, items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = Kind(rawValue: (try? c.decode(String.self, forKey: .kind)) ?? "") ?? .paragraph
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        level = try? c.decodeIfPresent(Int.self, forKey: .level)
        url = try? c.decodeIfPresent(String.self, forKey: .url)
        alt = try? c.decodeIfPresent(String.self, forKey: .alt)
        items = (try? c.decodeIfPresent([String].self, forKey: .items)) ?? []
    }
}

struct MediaAsset: Hashable, Sendable, Decodable {
    var kind: String
    var url: String
    var cachedURL: String?
    var alt: String?
    var width: Int?
    var height: Int?

    enum CodingKeys: String, CodingKey {
        case kind, url, alt, width, height
        case cachedURL = "cached_url"
    }
}

struct SourceFact: Hashable, Sendable, Decodable {
    var key: String
    var label: String
    var value: String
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

/// The backend labels buckets as `{"label": …, "count": …}`; older builds
/// used `name` / `platform`. Accept all of them so one renamed field never
/// drops the whole stats payload.
struct CategoryCount: Hashable, Sendable, Decodable {
    var name: String
    var count: Int

    init(name: String, count: Int) {
        self.name = name
        self.count = count
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        name = c.lenientString(AnyCodingKey("label")) ?? c.lenientString(AnyCodingKey("name")) ?? ""
        count = c.lenientInt(AnyCodingKey("count")) ?? 0
    }
}

struct PlatformCount: Hashable, Sendable, Decodable {
    var platform: String
    var count: Int

    init(platform: String, count: Int) {
        self.platform = platform
        self.count = count
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        platform = c.lenientString(AnyCodingKey("label")) ?? c.lenientString(AnyCodingKey("platform")) ?? ""
        count = c.lenientInt(AnyCodingKey("count")) ?? 0
    }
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
        archive = LinkItem.decodeArchive(container, key: key("archive"))
        media = LinkItem.decodeMedia(container, key: key("media"))
        blocks = LinkItem.decodeBlocks(container, key: key("original_content"))
        sourceFacts = (try? container.decodeIfPresent([SourceFact].self, forKey: key("source_facts"))) ?? []
        extractionStatus = (try? container.decodeIfPresent(ExtractionState.self, forKey: key("extraction")))?.status
        openedAt = container.lenientDate(key("opened_at"))

        // Slim list rows omit the body; fall back to the plain text when the
        // block stream is missing.
        if blocks.isEmpty, !contentText.isEmpty {
            blocks = [ContentBlock(kind: .paragraph, text: contentText, level: nil, url: nil, alt: nil, items: [])]
        }
    }

    private static func decodeArchive(_ container: KeyedDecodingContainer<AnyCodingKey>, key: AnyCodingKey) -> ArchiveSnapshot? {
        guard let object = try? container.decodeIfPresent(ArchiveFields.self, forKey: key) else { return nil }
        return ArchiveSnapshot(
            url: object.url,
            width: object.width,
            height: object.height,
            sourceURL: object.source_url,
            capturedAt: object.captured_at.flatMap(ISO8601.date(from:))
        )
    }

    private static func decodeMedia(_ container: KeyedDecodingContainer<AnyCodingKey>, key: AnyCodingKey) -> [MediaAsset] {
        (try? container.decodeIfPresent([MediaAsset].self, forKey: key)) ?? []
    }

    private static func decodeBlocks(_ container: KeyedDecodingContainer<AnyCodingKey>, key: AnyCodingKey) -> [ContentBlock] {
        guard let content = try? container.decodeIfPresent(OriginalContentFields.self, forKey: key) else { return [] }
        return content.blocks.map {
            ContentBlock(
                kind: ContentBlock.Kind(rawValue: $0.kind) ?? .paragraph,
                text: $0.text ?? "",
                level: $0.level,
                url: $0.url,
                alt: $0.alt,
                items: $0.items ?? []
            )
        }
    }

    private struct ArchiveFields: Decodable {
        var url: String
        var width: Int?
        var height: Int?
        var source_url: String?
        var captured_at: String?
    }

    private struct OriginalContentFields: Decodable {
        var blocks: [BlockFields]
    }

    private struct BlockFields: Decodable {
        var kind: String
        var text: String?
        var level: Int?
        var url: String?
        var alt: String?
        var items: [String]?
    }

    private struct ExtractionState: Decodable {
        var status: String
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