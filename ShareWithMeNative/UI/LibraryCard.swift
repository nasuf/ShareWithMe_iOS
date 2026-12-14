import SwiftUI

/// One card in the waterfall: the cover at its own ratio, then the title and
/// where it came from. Long-press opens the same actions as the detail page.
struct LibraryCard: View {
    let item: LinkItem
    let coverURL: String
    /// Receives the card's screen frame so the detail page can grow out of it.
    var onOpen: (CGRect?) -> Void
    var onLongPress: () -> Void
    @State private var screenFrame: CGRect = .zero
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        let hasCover = !coverURL.isEmpty
        Button {
            onOpen(screenFrame.width > 0 ? screenFrame : nil)
        } label: {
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
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { new in screenFrame = new }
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

/// The item on top of the library. Unlike a card it runs edge to edge under the status bar
/// and the page title, so the top of the library opens on the image itself and
/// fades into the page below.
struct FeaturedHero: View {
    let item: LinkItem
    let cover: String
    /// Why this item is on top, e.g. "还没看 · 收藏于 11月2日".
    var badge: String
    var badgeSymbol: String
    /// Receives the hero's screen frame when tapped.
    var onOpen: (CGRect) -> Void
    var menu: () -> AnyView
    /// Space kept clear at the top for the status bar and page title.
    var topInset: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @State private var screenFrame: CGRect = .zero

    var body: some View {
        let style = PlatformStyle.style(for: item.platform)
        let byline = [style.label,
                      item.category.trimmingCharacters(in: .whitespaces),
                      item.author?.trimmingCharacters(in: .whitespaces) ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        Button {
            if screenFrame.width > 0 { onOpen(screenFrame) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                ZStack {
                    if cover.isEmpty {
                        PlatformTextCover(platform: item.platform, markOffset: PlatformTextCover.heroMarkOffset)
                    } else {
                        CoverImage(urlString: cover)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    // Top scrim keeps the status bar and title legible on light images.
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(scheme == .dark ? 0.45 : 0.26), location: 0),
                            .init(color: .black.opacity(0.08), location: 0.35),
                            .init(color: .clear, location: 0.55),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    // A soft shade behind the hero's own title.
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.42),
                            .init(color: .black.opacity(scheme == .dark ? 0.42 : 0.3), location: 0.72),
                            .init(color: .black.opacity(0.1), location: 0.9),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                // The image dissolves into the page below instead of ending
                // on a hard edge.
                .mask(FeaturedHero.fadeMask)

                VStack(alignment: .leading, spacing: 4) {
                    Text(byline)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                    // Without a cover the title is the cover, set large.
                    Text(item.title.isEmpty ? item.sourceURL : item.title)
                        .font(.system(size: cover.isEmpty ? 30 : 24, weight: .bold))
                        .foregroundStyle(.white)
                        .lineSpacing(3)
                        .lineLimit(cover.isEmpty ? 4 : 2)
                        .shadow(color: .black.opacity(0.35), radius: 6)
                    Label(badge, systemImage: badgeSymbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .padding(.top, 2)
                }
                .padding(.horizontal, 22)
                .padding(.top, topInset)
                .padding(.bottom, 64)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { new in screenFrame = new }
        .contextMenu { menu() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(badge)，\(item.title)")
    }
}

extension FeaturedHero {
    /// Opaque at the top, fading to nothing at the bottom edge.
    static var fadeMask: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.8),
                .init(color: .black.opacity(0.6), location: 0.9),
                .init(color: .clear, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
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