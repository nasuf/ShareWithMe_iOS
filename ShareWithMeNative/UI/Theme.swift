import SwiftUI

/// The app's colour system, carried over from the Flutter tokens so the two
/// builds look like the same product. Light and dark are designed separately,
/// not derived by flipping.
struct AppTokens {
    var brightness: ColorScheme

    var isDark: Bool { brightness == .dark }

    var ink: Color { isDark ? hex(0xF0F3F8) : hex(0x0C1014) }
    var mutedInk: Color { isDark ? hex(0xAAB4C8) : hex(0x4A5568) }
    var accent: Color { isDark ? hex(0x5B9BFF) : hex(0x0062FF) }
    var mint: Color { isDark ? hex(0x7AB8FF) : hex(0x3B82F6) }
    var accentSoft: Color { isDark ? hex(0x1B2A44) : hex(0xDEEAFF) }
    var line: Color { isDark ? white(0.25) : hex(0x0C1014).opacity(0.1) }
    var surface: Color { isDark ? hex(0x0E1116) : hex(0xF1F3F7) }
    var backdropGradient: [Color] {
        isDark
            ? [hex(0x0A0D12), hex(0x0E1219), hex(0x0C1015)]
            : [hex(0xEAEEF4), hex(0xDDE4EE), hex(0xEFF1F4)]
    }
    var backdropVeil: Color { isDark ? hex(0x080B0F) : hex(0xF2F5FA) }
    var sheetFill: Color { isDark ? hex(0x1E2229) : .white }
    var elevatedShadow: Color { isDark ? .black : hex(0x14281E) }
    var success: Color { isDark ? hex(0x4ADE80) : hex(0x16A34A) }
    var danger: Color { isDark ? hex(0xFF7A7A) : hex(0xD93A3A) }
    var warningSurface: Color { isDark ? hex(0x2A1F0A) : hex(0xFFF7E8) }
    var warningBorder: Color { isDark ? hex(0x5A3E0F) : hex(0xF0DFC0) }

    func white(_ alpha: Double) -> Color { Color.white.opacity(alpha) }
}

func hex(_ value: UInt32) -> Color {
    Color(
        red: Double((value >> 16) & 0xFF) / 255,
        green: Double((value >> 8) & 0xFF) / 255,
        blue: Double(value & 0xFF) / 255
    )
}

extension View {
    /// Headlines in the app sit tighter and heavier than the system default —
    /// the Flutter build used SF Pro Display at w900 for large titles.
    func heavyTitle() -> some View {
        self.font(.system(size: 34, weight: .bold, design: .rounded))
            .tracking(-0.8)
    }

    func eyebrow() -> some View {
        self.font(.system(size: 13, weight: .semibold))
            .tracking(0.3)
    }
}

// MARK: - Platform identity

struct PlatformStyle {
    var color: Color
    var softColor: Color
    var label: String
    var symbol: String

    static func style(for platform: String) -> PlatformStyle {
        switch platform {
        case "小红书":
            return PlatformStyle(color: hex(0xFF2442), softColor: hex(0xFFEFF2), label: "小红书", symbol: "bookmark")
        case "今日头条":
            return PlatformStyle(color: hex(0xF04142), softColor: hex(0xFFEEEE), label: "头条", symbol: "newspaper")
        case "抖音", "TikTok":
            return PlatformStyle(color: hex(0x161823), softColor: hex(0xF2F2F4), label: "抖音", symbol: "play.circle")
        case "快手":
            return PlatformStyle(color: hex(0xFF6600), softColor: hex(0xFFF1E8), label: "快手", symbol: "video")
        case "哔哩哔哩":
            return PlatformStyle(color: hex(0x00A1D6), softColor: hex(0xEAF8FD), label: "B站", symbol: "tv")
        case "YouTube":
            return PlatformStyle(color: hex(0xFF0033), softColor: hex(0xFFECEF), label: "YouTube", symbol: "play.rectangle")
        case "知乎":
            return PlatformStyle(color: hex(0x1772F6), softColor: hex(0xEAF3FF), label: "知乎", symbol: "questionmark.bubble")
        case "微博":
            return PlatformStyle(color: hex(0xE6162D), softColor: hex(0xFFF0E9), label: "微博", symbol: "at")
        case "X", "Twitter":
            return PlatformStyle(color: hex(0x111111), softColor: hex(0xF0F0F0), label: "X", symbol: "xmark")
        case "Instagram":
            return PlatformStyle(color: hex(0xC13584), softColor: hex(0xF9EDF5), label: "Instagram", symbol: "camera")
        case "豆瓣":
            return PlatformStyle(color: hex(0x2E963D), softColor: hex(0xEDF7EF), label: "豆瓣", symbol: "film")
        case "高德地图":
            return PlatformStyle(color: hex(0x3478F6), softColor: hex(0xEDF3FF), label: "高德", symbol: "location")
        case "百度地图":
            return PlatformStyle(color: hex(0x376DFF), softColor: hex(0xEDF2FF), label: "百度地图", symbol: "map")
        case "京东":
            return PlatformStyle(color: hex(0xE1251B), softColor: hex(0xFFEEEC), label: "京东", symbol: "bag")
        case "淘宝":
            return PlatformStyle(color: hex(0xFF5000), softColor: hex(0xFFF0E8), label: "淘宝", symbol: "bag")
        case "天猫", "淘宝/天猫":
            return PlatformStyle(color: hex(0xFF0036), softColor: hex(0xFFEDF1), label: "天猫", symbol: "bag")
        case "微信读书":
            return PlatformStyle(color: hex(0x1AAD19), softColor: hex(0xEDF8ED), label: "微信读书", symbol: "book")
        case "微信公众号", "腾讯内容":
            return PlatformStyle(color: hex(0x07C160), softColor: hex(0xECF9F1), label: "微信", symbol: "bubble.left.and.bubble.right")
        case "GitHub", "GitLab", "掘金", "CSDN", "少数派", "IT之家":
            return PlatformStyle(color: hex(0x384152), softColor: hex(0xF0F2F5), label: "技术", symbol: "chevron.left.forwardslash.chevron.right")
        case "Apple Maps", "Google Maps", "大众点评", "美团":
            return PlatformStyle(color: hex(0x287CDA), softColor: hex(0xEDF4FC), label: "地点", symbol: "mappin")
        case "拼多多", "Amazon", "什么值得买":
            return PlatformStyle(color: hex(0xE58A16), softColor: hex(0xFFF5E5), label: "购物", symbol: "cart")
        default:
            return PlatformStyle(color: hex(0x0062FF), softColor: hex(0xEEF3F5), label: platform.isEmpty ? "网页" : platform, symbol: "link")
        }
    }

    /// Platforms that ship a real logo in the bundle.
    static func asset(for platform: String) -> String? {
        switch platform {
        case "今日头条": "toutiao"
        case "京东": "jd"
        case "天猫", "淘宝/天猫": "tmall"
        case "高德地图": "amap"
        case "百度地图": "baidu-map"
        default: nil
        }
    }
}