import SwiftUI
import UIKit

/// The library: a two-column waterfall of cards, the week's hero on top, and
/// the folder bar pinned under the header while the list scrolls.
struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    var tabBarHeight: CGFloat
    @State private var filterSheet = false
    @State private var actionsItem: LinkItem?
    @State private var editingItem: LinkItem?
    @State private var detailItem: OpenDetailRequest?
    /// Pairs each card with the page it zooms into.
    @Namespace private var zoomSpace
    #if DEBUG
    /// The launch hook opens a card once per process, not on every reappear.
    nonisolated(unsafe) private static var debugOpenedOnLaunch = false
    #endif
    @State private var confirmDelete: LinkItem?

    private func coverURL(_ item: LinkItem) -> String {
        let raw = item.imageURL?.trimmingCharacters(in: .whitespaces) ?? ""
        if raw.isEmpty { return "" }
        return BackendURL.resolveMedia(model.api.baseURL, raw)
    }

    private var featured: LinkItem? {
        let filtered = !model.query.isEmpty || !model.category.isEmpty || !model.platform.isEmpty
        guard !filtered else { return nil }
        let withCover = model.items.filter { !coverURL($0).isEmpty }
        guard !withCover.isEmpty else { return nil }
        let weekAgo = Date().addingTimeInterval(-7 * 86_400)
        let recent = withCover.filter { $0.createdAt > weekAgo }
        let pool = recent.isEmpty ? withCover : recent
        return pool.max { $0.importanceScore < $1.importanceScore }
    }

    private var gridItems: [LinkItem] {
        model.items.filter { $0.id != featured?.id }
    }

    /// Screen-space frame of each card, so the detail page can grow out of it.
    private let cardSpace = "library-cards"

    private func open(_ item: LinkItem, from rect: CGRect?, radius: CGFloat = 16) {
        detailItem = OpenDetailRequest(item: item, origin: rect, originRadius: radius)
    }

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        let stateError = model.error
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(tokens: tokens)
                if let error = model.error, !model.items.isEmpty {
                    ServiceUnavailableBanner { Task { await model.refresh() } }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                }
                // The hero runs edge to edge under the status bar and the
                // title, fading into the page, instead of sitting as a card.
                if let featured {
                    // The hero starts at the very top of the page, under the
                    // status bar and the title; its content is laid out
                    // beneath the pinned title rather than overlapping it.
                    // A stretchy header: whatever gap is left above it (the
                    // status bar, or a pull-to-refresh) is filled by the
                    // image itself, so it always reaches the top of the screen.
                    GeometryReader { geo in
                        let lift = max(geo.frame(in: .global).minY, 0)
                        FeaturedHero(
                            item: featured,
                            cover: coverURL(featured),
                            onOpen: { rect in open(featured, from: rect, radius: 0) },
                            menu: { AnyView(itemMenu(featured)) },
                            topInset: 168
                        )
                        .matchedTransitionSource(id: featured.id, in: zoomSpace)
                        .frame(width: geo.size.width, height: geo.size.height + lift)
                        .offset(y: -lift)
                    }
                    .frame(height: 620)
                    .padding(.top, -152)
                    .zIndex(-1)
                }
                folderBar(tokens: tokens)
                    .padding(.top, 10)
                    .onGeometryChange(for: Bool.self) { proxy in
                        proxy.frame(in: .global).minY < 72
                    } action: { pinned in
                        model.pinned = pinned
                    }
                if model.loading && model.items.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 90)
                } else if model.items.isEmpty && stateError != nil {
                    serviceUnavailableState
                } else if model.items.isEmpty {
                    emptyState
                } else {
                    WaterfallLayout(
                        items: gridItems,
                        isCovered: { item in !coverURL(item).isEmpty },
                        card: { item in
                            LibraryCard(
                                item: item,
                                coverURL: coverURL(item),
                                onOpen: { rect in open(item, from: rect) },
                                onLongPress: { actionsItem = item }
                            )
                            .matchedTransitionSource(id: item.id, in: zoomSpace) { source in
                                source.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        }
                    )
                    .padding(.horizontal, 16)
                    .coordinateSpace(name: cardSpace)
                }
            }
            .padding(.top, 72)
            .padding(.bottom, tabBarHeight + 90)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .refreshable { await model.refresh() }
        .sheet(isPresented: $filterSheet) { LibraryFilterSheet() }
        .sheet(item: $actionsItem) { item in ItemActionsSheet(item: item, edit: { editingItem = item }) }
        .sheet(item: $editingItem) { item in EditItemSheet(item: item) }
        // Xiaohongshu-style: the tapped card itself zooms into the page;
        // dragging the page down or swiping from the edge shrinks it back
        // into the same card, following the finger.
        .fullScreenCover(item: $detailItem) { request in
            DetailSheet(item: request.item, nativeZoom: true)
                .navigationTransition(.zoom(sourceID: request.item.id, in: zoomSpace))
        }
        // Debug-only hook so the card transition can be exercised from the
        // command line: `-openDetailOnLaunch 1` opens the first card after load.
        .task {
            #if DEBUG
            guard UserDefaults.standard.bool(forKey: "openDetailOnLaunch"), detailItem == nil,
                  !Self.debugOpenedOnLaunch else { return }
            Self.debugOpenedOnLaunch = true
            // `-layerSpeed 0.2` slows every Core Animation in the window,
            // system transitions included, so they can be sampled frame by frame.
            let speed = UserDefaults.standard.double(forKey: "layerSpeed")
            if speed > 0 {
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    for window in scene.windows { window.layer.speed = Float(speed) }
                }
            }
            // Wait for the library to load instead of a fixed delay.
            for _ in 0..<100 where featured == nil && gridItems.isEmpty {
                try? await Task.sleep(for: .milliseconds(200))
            }
            try? await Task.sleep(for: .milliseconds(800))
            print("openDetailOnLaunch: opening at", Date().timeIntervalSince1970)
            // `-openDetailGrid 1` opens the first waterfall card instead of the hero.
            let target = UserDefaults.standard.bool(forKey: "openDetailGrid")
                ? (gridItems.first ?? featured) : (featured ?? gridItems.first)
            if let target {
                let radius: CGFloat = target.id == featured?.id ? 0 : 16
                open(target, from: CGRect(x: 16, y: 380, width: UIScreen.main.bounds.width - 32, height: 240), radius: radius)
                // `-closeDetailAfter <seconds>` exercises the shrink-back path.
                let after = UserDefaults.standard.double(forKey: "closeDetailAfter")
                if after > 0 {
                    try? await Task.sleep(for: .seconds(after))
                    print("closeDetailAfter: closing at", Date().timeIntervalSince1970)
                    detailItem = nil
                }
            }
            #endif
        }
        .confirmationDialog(
            "删除「\(confirmDelete?.title ?? "")」？",
            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let item = confirmDelete { Task { await model.delete(item) } }
                confirmDelete = nil
            }
            Button("取消", role: .cancel) { confirmDelete = nil }
        } message: {
            Text("删除后无法恢复，已归档的存档快照也会一起移除。")
        }
    }

    @ViewBuilder
    private func itemMenu(_ item: LinkItem) -> some View {
        Button { editingItem = item } label: { Label("编辑收藏夹与关键词", systemImage: "square.and.pencil") }
        Button {
            Task {
                await model.updateStatus(item, to: item.isFavorite ? "active" : "favorite")
            }
        } label: {
            Label(item.isFavorite ? "取消重要" : "标为重要", systemImage: item.isFavorite ? "star.slash" : "star")
        }
        Button {
            Task { await model.updateStatus(item, to: item.isArchived ? "active" : "archived") }
        } label: {
            Label(item.isArchived ? "移回资料库" : "归档", systemImage: item.isArchived ? "tray.and.arrow.up" : "archivebox")
        }
        Button { Task { await model.reanalyze(item) } } label: {
            Label("重新生成 AI 分析", systemImage: "sparkles")
        }
        Divider()
        Button(role: .destructive) { confirmDelete = item } label: { Label("删除", systemImage: "trash") }
    }

    private func header(tokens: AppTokens) -> some View {
        let filtersActive = model.statusFilter != .active || model.sortMode != .newest || !model.platform.isEmpty
        // Over the hero's image the title needs light ink and a soft shadow,
        // like the cover type on iOS's own cards.
        let onHero = featured != nil
        let ink = onHero ? Color.white : tokens.ink
        return HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(chineseDateLabel(.now)).eyebrow().foregroundStyle(onHero ? .white.opacity(0.85) : tokens.mutedInk)
                Text("资料库")
                    .heavyTitle()
                    .foregroundStyle(ink)
                    .shadow(color: onHero ? .black.opacity(0.3) : .clear, radius: 8)
            }
            .zIndex(1)
            Spacer()
            GlassCircleButton(symbol: "line.3.horizontal.decrease", accessibilityLabel: "筛选与排序", foreground: filtersActive ? tokens.accent : nil) {
                filterSheet = true
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 34)
    }

    private func folderBar(tokens: AppTokens) -> some View {
        let stats = model.stats
        let folders = (stats?.categories ?? []).sorted { $0.count > $1.count }.prefix(10)
        let total = stats?.total ?? model.items.count
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                FolderChip(label: "全部", count: total, selected: model.category.isEmpty) {
                    if !model.category.isEmpty { model.toggleCategory(model.category) }
                }
                if !model.platform.isEmpty {
                    FolderChip(label: PlatformStyle.style(for: model.platform).label, count: nil, selected: true, removable: true) {
                        model.togglePlatform(model.platform)
                    }
                }
                ForEach(Array(folders), id: \.name) { folder in
                    FolderChip(label: folder.name, count: folder.count, selected: model.category == folder.name) {
                        model.toggleCategory(folder.name)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .background {
            if model.pinned {
                Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bookmarks")
                .font(.system(size: 40))
                .foregroundStyle(.tint)
            Text("资料库还是空的")
                .font(.headline)
            Text("从其他 App 分享链接，或点右下角的 ＋ 收集。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 88)
        .padding(.horizontal, 32)
    }

    private var serviceUnavailableState: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 34))
                .foregroundStyle(.orange)
            Text("暂时无法连接资料服务").font(.headline)
            Text(model.error ?? "").font(.footnote).foregroundStyle(.secondary)
            Button("重新连接") { Task { await model.refresh() } }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }
}

/// Two columns; each card goes into whichever column is currently shorter so
/// covers of different heights interleave instead of forming rows.
struct WaterfallLayout<Item: Identifiable, Card: View>: View {
    let items: [Item]
    var isCovered: (Item) -> Bool = { _ in true }
    let card: (Item) -> Card

    var body: some View {
        let entries = items.map { ($0, isCovered($0) ? CGFloat(1.9) : CGFloat(1.35)) }
        let (left, right) = WaterfallLayout.split(entries)
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 10) { ForEach(left) { card($0) } }
            VStack(spacing: 10) { ForEach(right) { card($0) } }
        }
    }

    static func split<T: Identifiable>(_ entries: [(T, CGFloat)]) -> ([T], [T]) {
        var left: [(T, CGFloat)] = []
        var right: [(T, CGFloat)] = []
        var leftHeight = 0.0
        var rightHeight = 0.0
        for entry in entries {
            if leftHeight <= rightHeight {
                left.append(entry)
                leftHeight += entry.1
            } else {
                right.append(entry)
                rightHeight += entry.1
            }
        }
        return (left.map(\.0), right.map(\.0))
    }
}

func isVideoItem(_ item: LinkItem) -> Bool {
    let type = item.contentType.lowercased()
    return type.contains("video") || type.contains("视频") ||
        ["哔哩哔哩", "YouTube", "抖音", "TikTok", "快手"].contains(item.platform)
}

/// Deterministic, staggered cover ratios so neighbouring cards differ.
func coverAspect(_ item: LinkItem) -> CGFloat {
    if isVideoItem(item) { return 4 / 3 }
    let ratios: [CGFloat] = [0.75, 0.85, 1.0, 0.8]
    var hash = UInt64(5381)
    for byte in item.id.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
    return ratios[Int(hash % UInt64(ratios.count))]
}

struct FolderChip: View {
    let label: String
    let count: Int?
    let selected: Bool
    var removable = false
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label).font(.system(size: 14, weight: .semibold))
                if let count {
                    Text("\(count)").font(.system(size: 12, weight: .semibold)).opacity(0.62)
                }
                if removable {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                }
            }
            .foregroundStyle(selected ? tokens.surface : tokens.ink)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background {
                if selected {
                    Capsule().fill(tokens.ink)
                } else {
                    Capsule().fill(.clear).liquidGlassCapsule(interactive: true)
                }
            }
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}