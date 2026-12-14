import SwiftUI
import UIKit

/// A platform badge: the real logo where we ship one, otherwise the brand
/// colour with a matching SF Symbol.
struct PlatformBrandMark: View {
    let platform: String
    var size: CGFloat = 24
    var flat = false

    var body: some View {
        let style = PlatformStyle.style(for: platform)
        let radius = size * 0.28
        Group {
            if let asset = PlatformStyle.asset(for: platform), let image = UIImage(named: asset) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    style.color
                    Image(systemName: style.symbol)
                        .font(.system(size: size * 0.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.white.opacity(0.88), lineWidth: 0.75)
        }
        .shadow(color: flat ? .clear : style.color.opacity(0.16), radius: 6, x: 0, y: 3)
        .accessibilityHidden(true)
    }
}

/// The small pill that names the platform under a card.
struct PlatformTag: View {
    let platform: String

    var body: some View {
        let style = PlatformStyle.style(for: platform)
        HStack(spacing: 4) {
            PlatformBrandMark(platform: platform, size: 16, flat: true)
            Text(style.label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

struct SoftTag: View {
    let label: String
    var symbol: String?
    var color: Color = .accentColor
    var onDelete: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
            }
            Text(label).font(.system(size: 12.5, weight: .medium))
            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(color.opacity(0.7))
            }
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(color.opacity(0.12), in: Capsule())
    }
}

/// Relative time in the app's own words: 刚刚 / n 分钟前 / n 小时前 / n 天前,
/// then a date.
func relativeTime(_ date: Date, now: Date = .now) -> String {
    let seconds = now.timeIntervalSince(date)
    switch seconds {
    case ..<60: return "刚刚"
    case ..<3600: return "\(Int(seconds / 60)) 分钟前"
    case ..<86_400: return "\(Int(seconds / 3600)) 小时前"
    case ..<(86_400.0 * 7): return "\(Int(seconds / 86_400)) 天前"
    default:
        return date.formatted(.dateTime.year().month().day())
    }
}

/// `12月13日 星期日`, without pulling in a locale pack.
func chineseDateLabel(_ date: Date) -> String {
    let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    let calendar = Calendar(identifier: .gregorian)
    let day = calendar.component(.day, from: date)
    let month = calendar.component(.month, from: date)
    let weekday = weekdays[(calendar.component(.weekday, from: date) + 5) % 7]
    return "\(month)月\(day)日 星期\(weekday)"
}

/// Covers already downloaded this session, keyed by URL. A card and the
/// detail page it zooms into share one entry, so the page draws the card's
/// image on its very first frame instead of loading it again.
final class CoverCache: @unchecked Sendable {
    static let shared = CoverCache()
    private let images = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    /// Covers on screen right now, held regardless of the cache: the system
    /// empties an NSCache under memory pressure or in the background, and a
    /// card would then still show its image while the page it opens into
    /// found nothing and downloaded it again.
    private var pinned: [String: (image: UIImage, count: Int)] = [:]
    private let lock = NSLock()

    init() {
        images.totalCostLimit = 160 * 1024 * 1024
    }

    func cached(_ key: String) -> UIImage? {
        lock.withLock { pinned[key]?.image } ?? images.object(forKey: key as NSString)
    }

    func pin(_ key: String, _ image: UIImage) {
        lock.withLock { pinned[key] = (image, (pinned[key]?.count ?? 0) + 1) }
    }

    func unpin(_ key: String) {
        lock.withLock {
            guard let entry = pinned[key] else { return }
            pinned[key] = entry.count > 1 ? (entry.image, entry.count - 1) : nil
        }
    }

    func load(_ key: String) async -> UIImage? {
        if let hit = cached(key) { return hit }
        // Two views asking for the same cover share one download.
        let task: Task<UIImage?, Never> = lock.withLock {
            if let existing = inFlight[key] { return existing }
            let created = Task<UIImage?, Never>.detached(priority: .userInitiated) {
                guard let url = URL(string: key),
                      let (data, _) = try? await URLSession.shared.data(from: url),
                      let image = UIImage(data: data)
                else { return nil }
                // Decode off the main thread so the first draw is instant.
                return image.preparingForDisplay() ?? image
            }
            inFlight[key] = created
            return created
        }
        let image = await task.value
        lock.withLock { inFlight[key] = nil }
        if let image {
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            images.setObject(image, forKey: key as NSString, cost: cost)
        }
        return image
    }
}

/// A cover drawn from the platform's colour, for items saved without an
/// image. The library's top item and its detail page draw the same one, so
/// the zoom between them is one continuous surface.
struct PlatformTextCover: View {
    let platform: String
    /// How far down the faint platform symbol sits.
    var markOffset: CGFloat = 0
    /// Where the symbol sits on the library's top item and on its page, so
    /// it stays put as one grows into the other.
    static let heroMarkOffset: CGFloat = 150

    var body: some View {
        let style = PlatformStyle.style(for: platform)
        LinearGradient(
            colors: [style.color, style.color.mix(with: .black, by: 0.45)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(alignment: .topTrailing) {
            Image(systemName: style.symbol)
                .font(.system(size: 150, weight: .bold))
                .foregroundStyle(.white.opacity(0.1))
                .rotationEffect(.degrees(-12))
                .offset(x: 30, y: markOffset)
        }
        .clipped()
    }
}

/// A remote cover with the app's fallback treatment.
struct CoverImage: View {
    let urlString: String?
    var contentMode: ContentMode = .fill
    @State private var loaded: UIImage?
    @State private var loadedKey: String?
    @State private var failed = false
    @State private var pinnedKey: String?

    /// Read from the cache synchronously: a cover already shown elsewhere is
    /// drawn on the first frame, with no placeholder in between.
    private var image: UIImage? {
        (loadedKey == urlString ? loaded : nil) ?? urlString.flatMap { CoverCache.shared.cached($0) }
    }

    /// Holds the drawn cover in the cache while this view is on screen, so
    /// a page opening from it draws the very same image.
    private func pin(_ image: UIImage?) {
        let key = image == nil ? nil : urlString
        guard key != pinnedKey else { return }
        if let pinnedKey { CoverCache.shared.unpin(pinnedKey) }
        if let key, let image { CoverCache.shared.pin(key, image) }
        pinnedKey = key
    }

    var body: some View {
        let image = image
        let valid = urlString.flatMap { URL(string: $0) } != nil
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                } else if failed || !valid {
                    fallback
                } else {
                    fallback.shimmering()
                }
            }
            .clipped()
            .onAppear { pin(image) }
            .onChange(of: loadedKey) { pin(self.image) }
            .onChange(of: urlString) { pin(self.image) }
            .onDisappear { pin(nil) }
            .task(id: urlString) {
                failed = false
                guard let key = urlString, !key.isEmpty else { return }
                if let hit = CoverCache.shared.cached(key) {
                    // Keep it here too, so a later eviction can't blank it.
                    loaded = hit
                    loadedKey = key
                    return
                }
                let result = await CoverCache.shared.load(key)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    loaded = result
                    loadedKey = key
                    failed = result == nil
                }
            }
    }

    private var fallback: some View {
        LinearGradient(
            colors: [Color.secondary.opacity(0.16), Color.secondary.opacity(0.06)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            Image(systemName: "photo")
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
        }
    }
}

extension View {
    /// A quiet pulse while a cover loads; disabled under Reduce Motion.
    func shimmering() -> some View {
        modifier(Shimmer())
    }
}

private struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion ? 1 : (on ? 0.55 : 1))
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: on)
            .onAppear { on = true }
    }
}

/// A page's opening block: eyebrow, big title, line of context.
struct PageHeader: View {
    var eyebrow: String
    var title: String
    var subtitle: String
    var trailing: AnyView?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                if !eyebrow.isEmpty {
                    Text(eyebrow)
                        .eyebrow()
                        .foregroundStyle(.tint)
                        .fontWeight(.heavy)
                        .textCase(.uppercase)
                }
                Text(title).heavyTitle()
                Text(subtitle)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
            }
            Spacer(minLength: 0)
            if let trailing { trailing }
        }
        .padding(.horizontal, 2)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }
}

/// The banner shown where the service is unreachable but content is cached.
struct ServiceUnavailableBanner: View {
    var retry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(.orange)
            Text("暂时无法连接资料服务，显示的是上次的数据")
                .font(.system(size: 13.5))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("重试", action: retry)
                .font(.system(size: 13.5, weight: .semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}