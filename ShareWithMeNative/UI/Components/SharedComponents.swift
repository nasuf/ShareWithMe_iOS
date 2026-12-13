import SwiftUI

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

/// A remote cover with the app's fallback treatment.
struct CoverImage: View {
    let urlString: String?
    var contentMode: ContentMode = .fill

    var body: some View {
        Color.clear
            .overlay {
                if let urlString, let url = URL(string: urlString) {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                        if let image = phase.image {
                            image.resizable().aspectRatio(contentMode: contentMode)
                        } else if phase.error != nil {
                            fallback
                        } else {
                            fallback.shimmering()
                        }
                    }
                } else {
                    fallback
                }
            }
            .clipped()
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