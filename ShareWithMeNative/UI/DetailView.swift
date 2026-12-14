import AVKit
import SwiftUI

enum SourceStudio {
    static func openWebPage(_ item: LinkItem) {
        let raw = item.finalURL.isEmpty ? item.sourceURL : item.finalURL
        if let url = URL(string: raw) {
            UIApplication.shared.open(url)
        }
    }
}

/// The detail page: a full-bleed cover with a glass sheet of content pulled
/// up over it, a floating action bar, and the source and archive links.
struct DetailSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    let item: LinkItem
    /// Where the card the page grows out of sits on screen. The transition
    /// starts from this frame and radius and returns to it on close.
    var origin: CGRect? = nil
    var originRadius: CGFloat = 16
    /// Called when the user asks to close (back button or pull-down); the
    /// presenter owns the transition.
    var onClose: (() -> Void)? = nil
    /// Live pull distance, owned by the presenter so the page can be mapped
    /// back onto its card. Nil when opened without a card.
    var pull: Binding<CGFloat>? = nil
    /// Presented with the system zoom transition, which owns the
    /// interactive dismissal; the custom pull-down stays off then.
    var nativeZoom = false
    /// Set while the page grows out of the library's top item, from 0 (the
    /// size of the top item, whose frame is `origin`) to 1 (at rest). The
    /// cover stretches from the top item's image, the sheet rises out of its
    /// bottom edge, and the buttons come in last.
    var reveal: CGFloat? = nil
    @State private var menuOpen = false
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var archiveOpen = false
    @State private var scrollProgress: CGFloat = 0
    @State private var scrollOffset: CGFloat = 0
    // Downward drag while the sheet is already at its top: the page lifts
    // away from the finger, shrinks into a card, and dismissal begins when
    // the pull passes the half-way mark.
    @State private var localPull: CGFloat = 0

    private var pullValue: CGFloat { pull?.wrappedValue ?? localPull }

    private func setPull(_ value: CGFloat, animated: Bool = false) {
        let update = { if let pull { pull.wrappedValue = value } else { localPull = value } }
        if animated { withAnimation(.spring(response: 0.32, dampingFraction: 0.82), update) } else { update() }
    }
    @State private var pulling = false
    static let pullDistance: CGFloat = 170
    /// How long the opening transition runs before the page's data may change.
    static let openSettle: Duration = .milliseconds(650)
    private static let pullToClose: CGFloat = 0.45

    private var live: LinkItem {
        model.item(id: item.id) ?? model.items.first { $0.id == item.id } ?? item
    }

    private var cover: String {
        let raw = live.imageURL?.trimmingCharacters(in: .whitespaces) ?? ""
        return raw.isEmpty ? "" : BackendURL.resolveMedia(model.api.baseURL, raw)
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        // The outer reader keeps the real safe area; the inner one spans the
        // whole screen so the cover runs under the status bar and nothing
        // clips it at the safe-area edge.
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            let restCover = 460 + insets.top
            let restSheet = 300 + insets.top
            let p = reveal ?? 1
            let from = origin ?? CGRect(x: 0, y: 0, width: 0, height: restCover)
            // The cover starts as the top item's image, same place and size.
            let coverTop = reveal == nil ? 0 : from.minY * (1 - p)
            let coverHeight = reveal == nil ? restCover : from.height + (restCover - from.height) * p
            // Same image underneath, so only the top item's text fades away.
            let surface = reveal == nil ? 1 : min(max(p / 0.3, 0), 1)
            let chrome = reveal == nil ? 1 : min(max((p - 0.3) / 0.45, 0), 1)
            // The sheet rises from just below the top item's bottom edge, from
            // wherever it is scrolled to.
            let sheetTop = restSheet - scrollOffset
            let sheetDrop = reveal == nil ? 0 : (1 - p) * max(from.maxY + 4 - sheetTop, 0)
            GeometryReader { proxy in
            ZStack(alignment: .top) {
                // The cover stays put while the sheet scrolls over it and
                // settles back into focus when the sheet is pulled away.
                // The cover sits behind the sheet and softens as the sheet is
                // scrolled up over it, the way iOS's own cards do.
                Group {
                    if cover.isEmpty {
                        PlatformTextCover(platform: live.platform, markOffset: PlatformTextCover.heroMarkOffset)
                    } else {
                        CoverImage(urlString: cover)
                    }
                }
                    .frame(width: proxy.size.width, height: coverHeight)
                    .blur(radius: 22 * scrollProgress)
                    .scaleEffect(1 + 0.06 * scrollProgress)
                    .overlay {
                        LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .top, endPoint: .center)
                    }
                    .overlay {
                        Color.black.opacity(0.12 * scrollProgress)
                    }
                    .animation(.easeOut(duration: 0.18), value: scrollProgress)
                    // While growing out of the top item, the cover's lower
                    // edge dissolves the way the top item's does, then firms up.
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black, location: 0.8),
                                .init(color: .black.opacity(0.6 + 0.4 * p), location: 0.9),
                                .init(color: .black.opacity(p), location: 1),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .opacity(surface)
                    .offset(y: coverTop)

                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: restSheet)
                            // The pull-down moves the sheet itself; the scroll
                            // view's own rubber band past the top would move it
                            // too, a frame out of step, and the two shake.
                            .background(ScrollTopBounceLock(enabled: !nativeZoom, frozen: pulling))
                        sheetContent(tokens: tokens)
                            .padding(.horizontal, 26)
                            .padding(.top, 10)
                            .padding(.bottom, 120)
                            .frame(maxWidth: 780)
                            .frame(maxWidth: .infinity)
                            .background {
                                UnevenRoundedRectangle(topLeadingRadius: 36, topTrailingRadius: 36, style: .continuous)
                                    .fill(tokens.isDark ? tokens.sheetFill.opacity(0.86) : .white.opacity(0.82))
                                    .background(.ultraThinMaterial, in: UnevenRoundedRectangle(topLeadingRadius: 36, topTrailingRadius: 36, style: .continuous))
                                    .ignoresSafeArea(edges: .bottom)
                            }
                    }
                    // Moved inside the scroll view rather than moving the
                    // scroll view itself: the scroll view is a UIKit view,
                    // and moving it lands a frame out of step with the cover
                    // and the mask, which SwiftUI draws, so the sheet's top
                    // edge stutters against them.
                    .offset(y: sheetDrop)
                }
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, offset in
                    // 0 while the cover is in view; 1 once the sheet has
                    // scrolled under the top bar.
                    scrollProgress = min(max(offset / 240, 0), 1)
                    scrollOffset = max(offset, 0)
                }

                topBar(tokens: tokens)
                    .padding(.horizontal, 16)
                    .padding(.top, insets.top + 4)
                    .opacity(chrome)

                VStack {
                    Spacer()
                    actionBar(tokens: tokens)
                        .padding(.bottom, insets.bottom + 14)
                        .opacity(chrome)
                        .offset(y: 24 * (1 - chrome))
                }
            }
            // With a card origin the presenter maps the page onto its card
            // during the transition (and during an interactive pull); without
            // one the pull just shrinks the page in place.
            .scaleEffect(origin == nil ? 1 - 0.12 * pullProgress : 1, anchor: .top)
            .offset(y: origin == nil && pullValue > 0 ? pullValue * 0.4 : 0)
            .clipShape(RoundedRectangle(cornerRadius: origin == nil ? 30 * pullProgress : 0, style: .continuous))
            }
            .ignoresSafeArea()
        }
        .simultaneousGesture(
            // Measured on screen, so the page moving under the finger does
            // not feed back into the translation.
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { value in
                    let dy = value.translation.height
                    let dx = abs(value.translation.width)
                    guard dx < 40 else { return }
                    // Once a pull has begun it follows the finger both ways;
                    // the content does not scroll until the finger lifts.
                    if pulling || (dy > 0 && scrollProgress <= 0.01) {
                        pulling = true
                        // From a card the page follows the finger further and
                        // shrinks toward it; alone it stops at pullDistance.
                        setPull(min(max(dy, 0), origin == nil ? DetailSheet.pullDistance : 420))
                    } else if !pulling, pullValue != 0 {
                        setPull(0)
                    }
                }
                .onEnded { value in
                    guard pulling else { return }
                    pulling = false
                    let fast = value.predictedEndTranslation.height > 240
                    let closeAt = origin == nil ? DetailSheet.pullDistance * Self.pullToClose : 110
                    if pullValue >= closeAt || (fast && pullValue > 60) {
                        if onClose != nil {
                            // The presenter runs the shrink-back animation.
                            close()
                        } else {
                            withAnimation(.easeIn(duration: 0.18)) { setPull(DetailSheet.pullDistance * 1.6) }
                            close()
                        }
                    } else {
                        setPull(0, animated: true)
                    }
                },
            including: nativeZoom ? .subviews : .all
        )
        // Fetched right away, but applied only once the opening transition
        // has settled: new text or a new open time mid-transition re-lays out
        // the page (and the library under it) and stalls the animation.
        .task { await model.loadFull(item.id, settleAfter: Self.openSettle) }
        .task { await model.markOpened(item, settleAfter: Self.openSettle) }
        .onChange(of: live.contentText) { _, _ in
            // Full text arrived; the sheet re-renders from `live`.
        }
        .confirmationDialog("删除这条内容？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                Task {
                    if await model.delete(live) { close() }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后会从资料库移除：\(live.title)")
        }
        .sheet(isPresented: $editing) {
            EditItemSheet(item: live)
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(30)
        }
        .sheet(isPresented: $archiveOpen) {
            ArchiveViewer(item: live)
        }
    }

    private var pullProgress: CGFloat { min(max(pullValue / DetailSheet.pullDistance, 0), 1) }

    private func topBar(tokens: AppTokens) -> some View {
        HStack(spacing: 8) {
            GlassCircleButton(symbol: "chevron.left", accessibilityLabel: "返回", foreground: .white) { close() }
            Spacer()
            HStack(spacing: 0) {
                Button {
                    Task { await model.refreshContent(live) }
                } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                }
                Button { menuOpen = true } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .popover(isPresented: $menuOpen, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        menuItem("square.and.pencil", "编辑收藏夹与关键词") { editing = true }
                        menuItem(live.isArchived ? "tray.and.arrow.up" : "archivebox", live.isArchived ? "移回资料库" : "归档") {
                            Task { await model.updateStatus(live, to: live.isArchived ? "active" : "archived") }
                        }
                        menuItem("sparkles", "重新生成 AI 分析") { Task { await model.reanalyze(live) } }
                        Divider().padding(.vertical, 4)
                        menuItem("trash", "删除", role: .destructive) { confirmDelete = true }
                    }
                    .padding(6)
                    .frame(width: 240)
                    .presentationCompactAdaptation(.popover)
                }
            }
            .foregroundStyle(.white)
            .liquidGlassCapsule(interactive: true)
        }
    }

    private func menuItem(_ symbol: String, _ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role) {
            menuOpen = false
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 22)
                Text(title)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func sheetContent(tokens: AppTokens) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule().fill(tokens.ink.opacity(0.16)).frame(width: 36, height: 5).frame(maxWidth: .infinity)
                .padding(.bottom, 14)
            byline(tokens: tokens)
            Text(live.title)
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(tokens.ink)
                .textSelection(.enabled)
                .padding(.top, 12)
            summaryCard(tokens: tokens).padding(.top, 14)
            if !live.keywords.isEmpty || !visibleEntities(live).isEmpty {
                FlowTags(tags: live.keywords.map { ($0, false) } + visibleEntities(live).map { ($0, true) }) {
                    editing = true
                }
                .padding(.top, 14)
            }
            SheetHeading("正文").padding(.top, 26)
            ContentBody(item: model.item(id: live.id) ?? live, backendURL: model.api.baseURL)
                .padding(.top, 12)
            if !live.notes.trimmingCharacters(in: .whitespaces).isEmpty {
                SheetHeading("我的备注").padding(.top, 28)
                Text(live.notes).foregroundStyle(tokens.mutedInk).lineSpacing(4).padding(.top, 8)
            }
            SheetHeading("来源").padding(.top, 28)
            SourceFacts(facts: live.sourceFacts).padding(.top, 10)
            sourceLinks(tokens: tokens).padding(.top, 10)
        }
    }

    private func byline(tokens: AppTokens) -> some View {
        let style = PlatformStyle.style(for: live.platform)
        let author = live.author?.trimmingCharacters(in: .whitespaces) ?? ""
        let date = live.publishedAt ?? live.createdAt
        let chars = originalText(for: live).count
        let meta = [style.label, date.formatted(.dateTime.month().day()), chars > 0 ? "\(chars) 字" : nil]
            .compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 10) {
            if author.isEmpty {
                PlatformBrandMark(platform: live.platform, size: 34)
            } else {
                Text(String(author.prefix(1)).uppercased())
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(style.color)
                    .frame(width: 34, height: 34)
                    .background(style.softColor, in: Circle())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(author.isEmpty ? style.label : author)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tokens.ink)
                    .lineLimit(1)
                Text(meta).font(.system(size: 12)).foregroundStyle(tokens.mutedInk)
            }
            Spacer()
            if !live.category.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(live.category)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(tokens.accent)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(tokens.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func summaryCard(tokens: AppTokens) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("AI 摘要", systemImage: "sparkles")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tokens.accent)
            if live.analysisPending {
                Text("AI 分析中…").font(.system(size: 14)).foregroundStyle(tokens.mutedInk)
            } else {
                Text(live.summary.isEmpty ? "暂时没有摘要" : live.summary)
                    .font(.system(size: 14.5))
                    .foregroundStyle(tokens.ink)
                    .lineSpacing(4)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 13, trailing: 14))
        .background(tokens.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(tokens.accent.opacity(0.12))
        }
    }

    private func sourceLinks(tokens: AppTokens) -> some View {
        VStack(spacing: 0) {
            sourceRow(
                leading: { PlatformBrandMark(platform: live.platform, size: 30, flat: true) },
                title: "原网页",
                subtitle: live.host.isEmpty ? PlatformStyle.style(for: live.platform).label : live.host,
                trailing: "arrow.up.right",
                action: { SourceStudio.openWebPage(live) }
            )
            Divider().padding(.leading, 56)
            sourceRow(
                leading: {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 15))
                        .foregroundStyle(tokens.accent)
                        .frame(width: 30, height: 30)
                        .background(tokens.accentSoft, in: RoundedRectangle(cornerRadius: 8.4, style: .continuous))
                },
                title: "存档快照",
                subtitle: live.archive.map {
                    "保存于 " + ($0.capturedAt?.formatted(.dateTime.month().day().hour().minute()) ?? "此前")
                } ?? "尚未存档，可生成整页截图",
                trailing: "chevron.right",
                action: { archiveOpen = true }
            )
        }
        .background(tokens.isDark ? tokens.sheetFill : .white.opacity(0.7), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(tokens.line, lineWidth: 0.6)
        }
    }

    private func sourceRow(leading: () -> some View, title: String, subtitle: String, trailing: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                leading()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Text(subtitle).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: trailing).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func actionBar(tokens: AppTokens) -> some View {
        HStack(spacing: 4) {
            Button { editing = true } label: { Image(systemName: "square.and.pencil").frame(width: 44, height: 44) }
                .foregroundStyle(tokens.mutedInk)
            Button {
                Task { await model.updateStatus(live, to: live.isFavorite ? "active" : "favorite") }
            } label: {
                Image(systemName: live.isFavorite ? "star.fill" : "star").frame(width: 44, height: 44)
            }
            .foregroundStyle(live.isFavorite ? Color(red: 0.88, green: 0.63, blue: 0) : tokens.mutedInk)
            Button {
                SourceStudio.openWebPage(live)
            } label: {
                Label("打开原文", systemImage: "arrow.up.right")
                    .font(.system(size: 15, weight: .semibold))
                    .labelStyle(TrailingIconLabelStyle())
                    .padding(.horizontal, 18)
                    .frame(height: 46)
                    .background(tokens.accent, in: Capsule())
                    .foregroundStyle(.white)
            }
            .padding(.leading, 4)
        }
        .padding(5)
        .liquidGlassCapsule(interactive: false)
    }
}

struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon
        }
    }
}

struct SheetHeading: View {
    let label: String
    init(_ label: String) { self.label = label }
    var body: some View {
        Text(label).font(.system(size: 16, weight: .bold))
    }
}

private struct FlowTags: View {
    let tags: [(String, Bool)]
    var onAdd: () -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                Text(tag.0)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tag.1 ? .secondary : Color.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(tag.1 ? Color.primary.opacity(0.05) : Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

/// Entities worth showing: not the platform, the folder or one of the
/// keywords again, and unique.
func visibleEntities(_ item: LinkItem) -> [String] {
    let reserved = Set(
        [item.platform, item.category] + item.keywords
    ).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
    var seen = Set<String>()
    return item.entities.compactMap { entity in
        let value = entity.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, !reserved.contains(value.lowercased()), seen.insert(value.lowercased()).inserted else { return nil }
        return value
    }
}

func originalText(for item: LinkItem) -> String {
    if !item.contentText.isEmpty { return item.contentText }
    return item.summaryDescription
}

/// The article body, rendered block by block the way the original extraction
/// produced it: headings, paragraphs, quotes, code, captions and images
/// (served from the backend's cached copies when it has them).
struct ContentBody: View {
    let item: LinkItem
    let backendURL: String

    private func imageURL(_ url: String, alt: String?) -> String {
        let cached = item.media.first { $0.url == url }?.cachedURL
        return BackendURL.resolveMedia(backendURL, cached ?? url)
    }

    var body: some View {
        let blocks = item.blocks
        if blocks.isEmpty && item.contentText.isEmpty {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正文加载中…").font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func blockView(_ block: ContentBlock) -> some View {
        switch block.kind {
        case .heading:
            Text(block.text)
                .font(.system(size: block.level == 1 ? 21 : block.level == 2 ? 18 : 16.5, weight: .bold))
                .padding(.top, 6)
                .textSelection(.enabled)
        case .paragraph:
            Text(block.text)
                .font(.system(size: 16))
                .lineSpacing(7)
                .textSelection(.enabled)
        case .quote:
            HStack(alignment: .top, spacing: 10) {
                Capsule().fill(Color.accentColor.opacity(0.5)).frame(width: 3)
                Text(block.text)
                    .font(.system(size: 15.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(6)
                    .textSelection(.enabled)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code:
            ScrollView(.horizontal) {
                Text(block.text)
                    .font(.system(size: 13.5, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
            }
            .scrollIndicators(.hidden)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .listItem:
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(Color.secondary).frame(width: 5, height: 5).padding(.top, 8)
                Text(block.text).font(.system(size: 16)).lineSpacing(6).textSelection(.enabled)
            }
        case .caption:
            Text(block.text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        case .image:
            if let url = block.url {
                CoverImage(urlString: imageURL(url, alt: block.alt), contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel(block.alt ?? "文章图片")
            }
        }
    }
}

/// The archive screenshot: a very tall page image, shown full width and
/// zoomable, served from the backend as JPEG.
struct ArchiveViewer: View {
    let item: LinkItem
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @State private var lastZoom: CGFloat = 1

    var body: some View {
        NavigationStack {
            Group {
                if let archive = item.archive, let url = URL(string: BackendURL.resolveMedia(model.api.baseURL, archive.url)) {
                    ScrollView([.vertical, .horizontal]) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: (UIScreen.main.bounds.width - 16) * zoom)
                            case .failure:
                                ContentUnavailableView("存档图片不可用", systemImage: "photo.badge.exclamationmark")
                                    .frame(maxWidth: .infinity).padding(.vertical, 80)
                            default:
                                ProgressView("加载存档…").frame(maxWidth: .infinity).padding(.vertical, 100)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in zoom = min(max(lastZoom * value.magnification, 1), 4) }
                            .onEnded { _ in lastZoom = zoom }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.3)) {
                            zoom = zoom > 1 ? 1 : 2
                            lastZoom = zoom
                        }
                    }
                } else {
                    ContentUnavailableView("尚未存档", systemImage: "photo.on.rectangle", description: Text("原链接当前还没有可用的整页截图。"))
                }
            }
            .navigationTitle("存档快照")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
                if item.archive != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            SourceStudio.openWebPage(item)
                        } label: {
                            Image(systemName: "safari")
                        }
                        .accessibilityLabel("在浏览器查看原网页")
                    }
                }
            }
        }
    }
}

/// Source facts the backend extracted (account, publish date, content kind).
struct SourceFacts: View {
    let facts: [SourceFact]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if !facts.isEmpty {
            let tokens = AppTokens(brightness: scheme)
            FlowLayout(spacing: 8) {
                ForEach(facts, id: \.key) { fact in
                    HStack(spacing: 4) {
                        Text(fact.label).foregroundStyle(tokens.mutedInk)
                        Text(fact.value).fontWeight(.semibold)
                    }
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(tokens.ink.opacity(0.05), in: Capsule())
                }
            }
        }
    }
}

/// Keeps the enclosing scroll view from rubber-banding past its top, while
/// leaving the bounce at the bottom alone, and holds it still while `frozen`.
/// The detail page's pull-down moves the page itself; with the scroll view
/// also following the finger (which, as the page moves down under it, reads
/// as an upward scroll), the two fight and the content shakes.
struct ScrollTopBounceLock: UIViewRepresentable {
    var enabled: Bool
    var frozen = false

    func makeUIView(context: Context) -> LockView { LockView() }

    func updateUIView(_ view: LockView, context: Context) {
        view.enabled = enabled
        view.frozen = enabled && frozen
    }

    final class LockView: UIView {
        var enabled = true
        var frozen = false {
            didSet {
                guard frozen != oldValue, let scrollView else { return }
                // Disabling the pan ends the scroll view's part of the drag;
                // the pull's own gesture carries on.
                scrollView.panGestureRecognizer.isEnabled = !frozen
                if frozen {
                    scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: -scrollView.adjustedContentInset.top), animated: false)
                }
            }
        }
        private weak var scrollView: UIScrollView?
        private var observation: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observation = nil
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            guard let scrollView = ancestor as? UIScrollView else { return }
            self.scrollView = scrollView
            // Bouncing is switched off while the page rests at its top, and
            // back on once it scrolls, so the bottom still bounces. Writing the
            // offset back instead would re-enter this observer.
            observation = scrollView.observe(\.contentOffset, options: [.initial, .new]) { [weak self] scrollView, _ in
                guard let self, self.enabled else { return }
                let atTop = scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top + 0.5
                if scrollView.bounces == atTop { scrollView.bounces = !atTop }
            }
        }
    }
}

