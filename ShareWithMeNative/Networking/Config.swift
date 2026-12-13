import Foundation
import SwiftUI

enum BuildConfig {
    /// Overridable at build time: `SWIFT_ACTIVE_COMPILATION_CONDITIONS` or a
    /// `SHARE_WITH_ME_BACKEND_URL` entry in the Info.plist. Matches the
    /// Flutter default so an install carries over without setup.
    static let defaultBackendURL = "http://192.210.235.115:8080"
    static let defaultAPIToken = ""

    static var backendURL: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: "ShareWithMeBackendURL") as? String,
           !value.isEmpty {
            return value
        }
        return defaultBackendURL
    }

    static var apiToken: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: "ShareWithMeAPIToken") as? String,
           !value.isEmpty {
            return value
        }
        return defaultAPIToken
    }
}

/// Local preferences, stored in the shared App Group so the share extension
/// and the app read the same backend and clipboard bookkeeping.
enum SettingsStore {
    static let suiteName = "group.com.sharewithme.shareWithMe"
    private static let backendKey = "share.backendURL"
    private static let tokenKey = "share.apiToken"
    private static let themeKey = "share.themeMode"
    private static let lastClipboardKey = "share.lastClipboardImport"
    private static let lastClipboardChangeKey = "share.lastClipboardChangeCount"
    private static let heroHiddenKey = "share.heroHiddenIDs"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    static var backendURL: String {
        get { defaults.string(forKey: backendKey) ?? BuildConfig.backendURL }
        set { defaults.set(newValue, forKey: backendKey) }
    }

    static var apiToken: String {
        get { defaults.string(forKey: tokenKey) ?? BuildConfig.apiToken }
        set { defaults.set(newValue, forKey: tokenKey) }
    }

    static var themeMode: AppThemeMode {
        get { AppThemeMode(rawValue: defaults.string(forKey: themeKey) ?? "") ?? .system }
        set { defaults.set(newValue.rawValue, forKey: themeKey) }
    }

    static var lastClipboardImport: String? {
        get { defaults.string(forKey: lastClipboardKey) }
        set { defaults.set(newValue, forKey: lastClipboardKey) }
    }

    /// The pasteboard's change count when the app last looked at it. Reading
    /// the count never shows the paste prompt, so an unchanged clipboard is
    /// skipped without asking.
    static var lastClipboardChangeCount: Int {
        get { defaults.integer(forKey: lastClipboardChangeKey) }
        set { defaults.set(newValue, forKey: lastClipboardChangeKey) }
    }

    /// Items the user asked never to show at the top of the library again.
    static var heroHiddenIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: heroHiddenKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: heroHiddenKey) }
    }
}

enum AppThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }

    var icon: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum BackendURL {
    /// Same normalisation rules as the app always had: a bare host gets
    /// http://, the scheme must be http(s), credentials and query strings are
    /// rejected out loud so the mistake is visible while typing.
    static func normalize(_ input: String) throws -> String {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw BackendURLError.empty }
        if value.range(of: #"^[a-zA-Z][a-zA-Z0-9+.-]*://"#, options: .regularExpression) == nil {
            value = "http://" + value
        }
        guard var components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(),
              components.host?.isEmpty == false
        else { throw BackendURLError.invalid }
        guard scheme == "http" || scheme == "https" else { throw BackendURLError.scheme }
        guard (components.user ?? "").isEmpty, (components.password ?? "").isEmpty else {
            throw BackendURLError.credentials
        }
        if components.path == "/" { components.path = "" }
        while components.path.hasSuffix("/") { components.path.removeLast() }
        components.query = nil
        components.fragment = nil
        guard let url = components.url else { throw BackendURLError.invalid }
        return url.absoluteString
    }

    static func isPrivateHost(_ host: String) -> Bool {
        let value = host.lowercased()
        if ["localhost", "127.0.0.1", "0.0.0.0", "::1", "10.0.2.2"].contains(value) { return true }
        let parts = value.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (127, _), (192, 168): return true
        case (172, 16...31): return true
        case (169, 254): return true
        default: return false
        }
    }

    static func resolveMedia(_ base: String, _ imageURL: String) -> String {
        let value = imageURL.trimmingCharacters(in: .whitespaces)
        if value.isEmpty { return "" }
        if value.range(of: #"^[a-zA-Z][a-zA-Z0-9+.-]*://"#, options: .regularExpression) != nil {
            return value
        }
        var cleanBase = base
        if cleanBase.hasSuffix("/") { cleanBase.removeLast() }
        return cleanBase + (value.hasPrefix("/") ? value : "/" + value)
    }
}

enum BackendURLError: LocalizedError {
    case empty, invalid, scheme, credentials

    var errorDescription: String? {
        switch self {
        case .empty: "后端地址不能为空"
        case .invalid: "请输入有效的后端地址"
        case .scheme: "后端地址必须使用 http 或 https"
        case .credentials: "后端地址不要包含账号、查询参数或片段"
        }
    }
}

/// Loose link extraction used for the rows in the task list before the
/// backend answers. The backend re-extracts authoritatively (it also knows
/// bare domains and short-link hosts).
enum LinkScanner {
    /// A URL runs until whitespace, an ideographic space, the first
    /// non-ASCII character, or one of the punctuation marks that end a
    /// sentence or a quoted link.
    private static let terminators: Set<Character> = [
        " ", "\u{3000}", "\n", "\t", "\r",
        "（", "）", "(", ")", "，", "。", "、", "；", ";", ",",
        "“", "”", "「", "」", "《", "》", "【", "】", "〈", "〉",
        "\"", "'", "<", ">",
    ]

    static func urls(in text: String) -> [String] {
        var found: [String] = []
        var seen = Set<String>()
        var rest = text[...]
        while let start = rest.range(of: "http")?.lowerBound {
            rest = rest[start...]
            guard rest.hasPrefix("http://") || rest.hasPrefix("https://") else {
                rest = rest.dropFirst()
                continue
            }
            // Share texts glue the link to Chinese prose (`…/复制此链接`), and
            // real URLs are ASCII, so the first non-ASCII run ends it.
            let url = String(rest.prefix { !terminators.contains($0) && $0.isASCII })
            rest = rest.dropFirst(url.count)
            var cleaned = url
            while let last = cleaned.last, ".,;:!?）)]、》。".contains(last) {
                cleaned.removeLast()
            }
            if cleaned.count > "https://".count, seen.insert(cleaned).inserted {
                found.append(cleaned)
            }
        }
        return found
    }

    static func firstURL(in text: String) -> String? { urls(in: text).first }
}