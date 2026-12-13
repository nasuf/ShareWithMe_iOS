import Charts
import SwiftUI

/// The review surface: how the collection splits across platforms, where it
/// is concentrated, what came in recently, and the AI's read of it.
struct InsightsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var detailItem: LinkItem?

    private let palette: [Color] = [
        hex(0x3B82F6), hex(0x8B5CF6), hex(0xEC4899), hex(0xF59E0B),
        hex(0x10B981), hex(0x06B6D4), hex(0xF97316), hex(0xB8BEC4),
    ]

    private struct Segment: Identifiable {
        let id: String
        let count: Int
        let color: Color
    }

    private var segments: [Segment] {
        let platforms = (model.stats?.platforms ?? []).sorted { $0.count > $1.count }
        let shown = platforms.prefix(7)
        var result = shown.enumerated().map { index, bucket in
            Segment(id: bucket.platform, count: bucket.count, color: palette[index % palette.count])
        }
        let rest = platforms.dropFirst(7).reduce(0) { $0 + $1.count }
        if rest > 0 { result.append(Segment(id: "其他", count: rest, color: palette[7])) }
        return result
    }

    private var topFolder: CategoryCount? {
        (model.stats?.categories ?? []).max { $0.count < $1.count }
    }

    private var total: Int { model.stats?.total ?? model.items.count }

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(
                    eyebrow: "全部收藏 · 截至今天",
                    title: "洞察",
                    subtitle: "看清你最近在关注什么"
                )
                platformMix(tokens: tokens)
                HStack(alignment: .top, spacing: 12) {
                    topFolderCard(tokens: tokens)
                    recentCovers(tokens: tokens)
                }
                if let digest = model.digest {
                    digestCard(digest, tokens: tokens)
                }
                chipCard("收藏夹", buckets: (model.stats?.categories ?? []).map { ($0.name, $0.count) }, tokens: tokens)
                chipCard("高频标签", buckets: tagBuckets, tokens: tokens)
            }
            .padding(.horizontal, 16)
            .padding(.top, 72)
            .padding(.bottom, 140)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .refreshable { await model.refresh() }
        .sheet(item: $detailItem) { item in
            DetailSheet(item: item).presentationDetents([.large])
        }
    }

    private var tagBuckets: [(String, Int)] {
        var counts: [String: Int] = [:]
        for item in model.items { for keyword in item.keywords where !keyword.isEmpty { counts[keyword, default: 0] += 1 } }
        return counts.sorted { $0.value > $1.value }.prefix(14).map { ($0.key, $0.value) }
    }

    private func platformMix(tokens: AppTokens) -> some View {
        let segs = segments
        return HStack(spacing: 18) {
            ZStack {
                Chart(segs) { segment in
                    SectorMark(
                        angle: .value("数量", segment.count),
                        innerRadius: .ratio(0.72),
                        angularInset: 1.6
                    )
                    .cornerRadius(2)
                    .foregroundStyle(segment.color)
                }
                VStack(spacing: 3) {
                    Text("\(total)").font(.system(size: 34, weight: .bold)).tracking(-1)
                    Text("条收藏").font(.system(size: 11, weight: .semibold)).foregroundStyle(tokens.mutedInk)
                }
            }
            .frame(width: 124, height: 124)

            VStack(alignment: .leading, spacing: 9) {
                if segs.isEmpty {
                    Text("还没有收藏").foregroundStyle(tokens.mutedInk)
                } else {
                    ForEach(segs) { segment in
                        HStack(spacing: 8) {
                            Circle().fill(segment.color).frame(width: 9, height: 9)
                            Text(PlatformStyle.style(for: segment.id).label)
                                .font(.system(size: 14))
                                .lineLimit(1)
                            Spacer()
                            Text("\(segment.count)").font(.system(size: 14, weight: .bold))
                        }
                    }
                }
            }
        }
        .padding(18)
        .liquidGlassRounded(30)
    }

    private func topFolderCard(tokens: AppTokens) -> some View {
        let folder = topFolder
        let share = folder == nil || total == 0 ? 0 : Double(folder!.count) / Double(total)
        return Button {
            if let folder { model.openCategory(folder.name) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("最大收藏夹").font(.system(size: 13, weight: .semibold)).foregroundStyle(tokens.mutedInk)
                Text(folder?.name ?? "—")
                    .font(.system(size: 28, weight: .bold))
                    .tracking(-0.6)
                    .foregroundStyle(tokens.accent)
                    .lineLimit(1)
                Spacer(minLength: 12)
                ProgressView(value: share).tint(tokens.accent)
                Text(folder == nil ? "暂无" : "\(folder!.count) / \(total) 条")
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.mutedInk)
            }
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
            .padding(16)
            .background(tokens.isDark ? tokens.sheetFill : .white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.97))
    }

    private func recentCovers(tokens: AppTokens) -> some View {
        let recent = model.items.sorted { $0.createdAt > $1.createdAt }
        let withCovers = recent.filter { !($0.imageURL ?? "").trimmingCharacters(in: .whitespaces).isEmpty }.prefix(3)
        let categories = recent.prefix(6).compactMap { $0.category.isEmpty ? nil : $0.category }
        let summary = Array(Set(categories)).prefix(4).joined(separator: "、")
        return VStack(alignment: .leading, spacing: 10) {
            Text("最近收藏").font(.system(size: 13, weight: .semibold)).foregroundStyle(tokens.mutedInk)
            HStack(spacing: -14) {
                ForEach(Array(withCovers)) { item in
                    Button { detailItem = item } label: {
                        CoverImage(urlString: BackendURL.resolveMedia(model.api.baseURL, item.imageURL ?? ""))
                            .frame(width: 44, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(tokens.surface, lineWidth: 2)
                            }
                    }
                    .buttonStyle(PressableStyle())
                }
                if withCovers.isEmpty {
                    Text("暂无").font(.system(size: 13)).foregroundStyle(tokens.mutedInk)
                }
            }
            Spacer(minLength: 0)
            Text(summary.isEmpty ? "暂无" : summary)
                .font(.system(size: 12))
                .foregroundStyle(tokens.mutedInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
        .padding(16)
        .background(tokens.isDark ? tokens.sheetFill : .white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func digestCard(_ digest: CollectionDigest, tokens: AppTokens) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("AI 总结", systemImage: "sparkles")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tokens.accent)
            if let focus = digest.focusSummary, !focus.isEmpty {
                Text(focus).font(.system(size: 15)).lineSpacing(5)
            }
            ForEach((digest.cleanupSuggestions ?? []).prefix(2), id: \.self) { suggestion in
                HStack(alignment: .top, spacing: 8) {
                    Circle().fill(tokens.accent).frame(width: 5, height: 5).padding(.top, 7)
                    Text(suggestion).font(.system(size: 14)).foregroundStyle(tokens.mutedInk).lineSpacing(3)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
        .background(tokens.isDark ? tokens.sheetFill : .white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func chipCard(_ title: String, buckets: [(String, Int)], tokens: AppTokens) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 16, weight: .bold))
            FlowLayout(spacing: 8) {
                ForEach(Array(buckets.enumerated()), id: \.offset) { _, bucket in
                    Button {
                        if title == "收藏夹" { model.openCategory(bucket.0) }
                    } label: {
                        HStack(spacing: 6) {
                            Text(bucket.0).font(.system(size: 14))
                            Text("\(bucket.1)").font(.system(size: 12, weight: .bold)).foregroundStyle(tokens.mutedInk)
                        }
                        .foregroundStyle(tokens.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(tokens.ink.opacity(0.08), in: Capsule())
                        .overlay { Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 0.8) }
                    }
                    .buttonStyle(PressableStyle(scale: 0.95))
                }
                if buckets.isEmpty {
                    Text("暂无").font(.system(size: 13)).foregroundStyle(tokens.mutedInk)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(tokens.isDark ? tokens.sheetFill : .white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}