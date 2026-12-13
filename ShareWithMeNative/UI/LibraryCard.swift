import SwiftUI

/// One card in the waterfall: the cover at its own ratio, then the title and
/// where it came from. Long-press opens the same actions as the detail page.
struct LibraryCard: View {
    let item: LinkItem
    let coverURL: String
    var onOpen: () -> Void
    var onLongPress: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        let hasCover = !coverURL.isEmpty
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    if hasCover {
                        CoverImage(urlString: coverURL)
                    } else {
                        platformFallback
                    }
                    if isVideoItem(item) {
                        VStack {
                            Spacer()
                            HStack {
                                Spacer()
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.4), radius: 3)
                                    .padding(8)
                            }
                        }
                    }
                    if item.isFavorite {
                        VStack {
                            HStack {
                                Spacer()
                                Image(systemName: "star.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(red: 1, green: 0.77, blue: 0.24))
                                    .padding(5)
                                    .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .padding(8)
                            }
                            Spacer()
                        }
                    }
                }
                .aspectRatio(hasCover ? coverAspect(item) : 1.25, contentMode: .fit)
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 7) {
                    Text(item.title.isEmpty ? item.sourceURL : item.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tokens.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(2)
                    if item.analysisPending {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("AI 分析中…").font(.system(size: 11.5)).foregroundStyle(tokens.mutedInk)
                        }
                    } else {
                        PlatformTag(platform: item.platform)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
            }
            .background(tokens.isDark ? tokens.sheetFill : .white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(tokens.isDark ? 0.08 : 0.6), lineWidth: 0.6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .contextMenu {
            Button { onLongPress() } label: { Label("更多操作", systemImage: "ellipsis.circle") }
        }
        .accessibilityElement(children: .combine)
    }

    private var platformFallback: some View {
        let style = PlatformStyle.style(for: item.platform)
        return ZStack {
            (scheme == .dark ? style.color.opacity(0.18) : style.softColor)
            PlatformBrandMark(platform: item.platform, size: 36)
        }
    }
}

/// The week's hero: the most important item with a cover from the last seven
/// days, else the newest one with a cover.
struct FeaturedCard: View {
    let item: LinkItem
    let cover: String

    var body: some View {
        let style = PlatformStyle.style(for: item.platform)
        let byline = [style.label,
                      item.category.trimmingCharacters(in: .whitespaces),
                      item.author?.trimmingCharacters(in: .whitespaces) ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        ZStack(alignment: .bottom) {
            CoverImage(urlString: cover)
                .frame(height: 244)
            if isVideoItem(item) {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(.white.opacity(0.94))
                    .shadow(color: .black.opacity(0.3), radius: 8)
                    .frame(maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(byline)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                Text(item.title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .lineSpacing(3)
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.35), radius: 5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial.opacity(0.6), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(10)
        }
        .frame(height: 244)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(alignment: .topLeading) {
            Text("本周精选")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(.black.opacity(0.22), in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .padding(14)
        }
        .shadow(color: .black.opacity(0.2), radius: 20, x: 0, y: 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("本周精选，\(item.title)")
    }
}

/// The long-press menu from the library: edit, important, archive,
/// re-analyse. Presented as a sheet; each row dismisses first.
struct ItemActionsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: LinkItem
    var edit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(item.title)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 10)
            action("square.and.pencil", "编辑收藏夹与关键词") {
                dismiss()
                edit()
            }
            action(item.isFavorite ? "star.slash" : "star", item.isFavorite ? "取消重要" : "标为重要") {
                dismiss()
                Task { await model.updateStatus(item, to: item.isFavorite ? "active" : "favorite") }
            }
            action(item.isArchived ? "tray.and.arrow.up" : "archivebox", item.isArchived ? "移回资料库" : "归档") {
                dismiss()
                Task { await model.updateStatus(item, to: item.isArchived ? "active" : "archived") }
            }
            action("sparkles", "重新生成 AI 分析") {
                dismiss()
                Task { await model.reanalyze(item) }
            }
        }
        .padding(.bottom, 12)
        .presentationDetents([.height(300)])
        .presentationBackground(.regularMaterial)
        .presentationCornerRadius(30)
        .presentationDragIndicator(.visible)
    }

    private func action(_ symbol: String, _ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 14) {
                Image(systemName: symbol).frame(width: 24)
                Text(title)
                Spacer()
            }
            .font(.system(size: 16))
            .foregroundStyle(.primary)
            .padding(.horizontal, 24)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}