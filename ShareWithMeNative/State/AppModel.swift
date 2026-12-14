import Foundation
import Observation
import UIKit

/// A detail page requested from elsewhere in the app.
struct OpenDetailRequest: Identifiable {
    let item: LinkItem
    /// Screen-space frame of the card it was tapped on, for the transition.
    var origin: CGRect? = nil
    var originRadius: CGFloat = 16
    var id: String { item.id + String(describing: origin) }
}

enum AppTab: Int, CaseIterable, Identifiable {
    case library, insights, settings

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .library: "资料库"
        case .insights: "洞察"
        case .settings: "设置"
        }
    }

    var symbol: String {
        switch self {
        case .library: "books.vertical"
        case .insights: "chart.line.uptrend.xyaxis"
        case .settings: "gearshape"
        }
    }
}

enum StatusFilter: String, CaseIterable, Identifiable {
    case active, favorite, archived

    var id: String { rawValue }

    var label: String {
        switch self {
        case .active: "全部"
        case .favorite: "收藏"
        case .archived: "归档"
        }
    }
}

enum SortMode: String, CaseIterable, Identifiable {
    case newest, oldest, importance

    var id: String { rawValue }

    var label: String {
        switch self {
        case .newest: "最新收录"
        case .oldest: "最早收录"
        case .importance: "重要性"
        }
    }
}

@Observable
@MainActor
final class AppModel {
    var api: APIClient {
        didSet { tasks.useAPI(api) }
    }
    let tasks: AnalysisTaskCenter

    var items: [LinkItem] = []
    var stats: CollectionStats?
    var digest: CollectionDigest?
    var analyzerStatus: AnalyzerStatus?
    var healthMessage: String?
    var error: String?
    var lastActionMessage: String?
    var loading = true
    var checkingAnalyzer = false
    var importingBackup = false

    var tab: AppTab = .library
    // The library's search field appears on demand from the tab bar's
    // magnifier and stays while a query is active.
    var searchOpen = false
    /// The library's filter & sort sheet, opened from the top toolbar.
    var filterOpen = false
    /// Items kept off the top of the library ("不再显示在顶部").
    private(set) var heroHidden = SettingsStore.heroHiddenIDs
    /// Whether the folder bar has scrolled to its pinned spot (drives the
    /// frosted band under it).
    var pinned = false
    var query = ""
    var category = ""
    var platform = ""
    var statusFilter: StatusFilter = .active
    var sortMode: SortMode = .newest

    var themeMode: AppThemeMode {
        didSet { SettingsStore.themeMode = themeMode }
    }

    /// Cover behind every tab-level page, fixed for the session.
    var backdropURL: String?

    /// Item to present over the app (from the task list or a deep link),
    /// with the card frame it should grow out of when there is one.
    var openDetail: OpenDetailRequest?

    private var fullItems: [String: LinkItem] = [:]
    private var fullLoads = Set<String>()
    private var coverRefreshes = Set<String>()
    private var autoCoverTried = Set<String>()
    private var analysisPolls = Set<String>()
    private var refreshSeq = 0
    private var queryTask: Task<Void, Never>?
    private var clipboardInFlight = false
    /// Set once the first library load is done; the clipboard waits for it
    /// so a paste prompt never sits in front of an empty page.
    private var bootstrapped = false
    private let handledClipboard = HandledClipboard()

    init() {
        let client = APIClient(baseURL: SettingsStore.backendURL, token: SettingsStore.apiToken)
        api = client
        tasks = AnalysisTaskCenter(api: client)
        themeMode = SettingsStore.themeMode
    }

    var isConfigured: Bool { api.isConfigured }

    var filteredItems: [LinkItem] {
        var result = items
        if !category.isEmpty { result = result.filter { $0.category == category } }
        if !platform.isEmpty { result = result.filter { $0.platform == platform } }
        return result
    }

    func item(id: String) -> LinkItem? {
        fullItems[id] ?? items.first { $0.id == id }
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        await refresh()
        bootstrapped = true
        #if DEBUG
        print("clipboard-debug: library loaded, items", items.count)
        #endif
        await maybeImportClipboard()
    }

    func setTheme(_ mode: AppThemeMode) {
        themeMode = mode
    }

    // MARK: - Filtering

    func setQuery(_ value: String) {
        query = value
        queryTask?.cancel()
        queryTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    func toggleCategory(_ value: String) {
        category = category == value ? "" : value
        Task { await refresh() }
    }

    func openCategory(_ value: String) {
        let folder = value.trimmingCharacters(in: .whitespaces)
        guard !folder.isEmpty else { return }
        category = folder
        tab = .library
        Task { await refresh() }
    }

    func togglePlatform(_ value: String) {
        platform = platform == value ? "" : value
        Task { await refresh() }
    }

    func setStatusFilter(_ value: StatusFilter) {
        statusFilter = value
        category = ""
        platform = ""
        Task { await refresh() }
    }

    func setSort(_ value: SortMode) {
        sortMode = value
        Task { await refresh() }
    }

    // MARK: - Backend settings

    func setBackend(url: String, token: String) async throws {
        let normalized = try BackendURL.normalize(url)
        SettingsStore.backendURL = normalized
        SettingsStore.apiToken = token.trimmingCharacters(in: .whitespaces)
        api = APIClient(baseURL: normalized, token: token.trimmingCharacters(in: .whitespaces))
        analyzerStatus = nil
        await refresh()
    }

    func checkAnalyzer() async {
        checkingAnalyzer = true
        do {
            analyzerStatus = try await api.checkAnalyzer()
        } catch {
            analyzerStatus = AnalyzerStatus(deepseekConfigured: false, message: error.localizedDescription)
        }
        checkingAnalyzer = false
    }

    func importJSONBackup(_ raw: String) async -> JSONImportResult? {
        importingBackup = true
        error = nil
        defer { importingBackup = false }
        do {
            let result = try await api.importJSON(raw)
            let added = result.createdCount ?? result.importedCount ?? 0
            let merged = result.mergedCount ?? 0
            lastActionMessage = "已导入 \(added + merged) 条：新增 \(added)，合并 \(merged)"
            await refresh()
            return result
        } catch {
            self.error = (error as? APIError)?.userMessage ?? error.localizedDescription
            return nil
        }
    }

    func exportJSON() async -> String? {
        do {
            return try await api.exportJSON()
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    // MARK: - Loading

    func refresh() async {
        refreshSeq += 1
        let seq = refreshSeq
        loading = items.isEmpty
        error = nil
        Task { await refreshHealth() }
        do {
            let fetched = try await api.listItems(
                query: query,
                category: category,
                platform: platform,
                status: statusFilter.rawValue,
                sort: sortMode.rawValue
            )
            guard seq == refreshSeq else { return }
            items = fetched
            for item in fetched where !(item.contentText.isEmpty && item.summary.isEmpty) {
                fullItems[item.id] = item
            }
            if backdropURL == nil, let cover = fetched.first(where: { !($0.imageURL ?? "").isEmpty })?.imageURL {
                backdropURL = BackendURL.resolveMedia(api.baseURL, cover)
            }
            loading = false
            Task { await refreshStaleCovers() }
            schedulePendingPolls()
            async let statsResult = try? api.stats(status: statusFilter.rawValue)
            async let digestResult = try? api.digest()
            if let stats = await statsResult, seq == refreshSeq { self.stats = stats }
            if let digest = await digestResult, seq == refreshSeq { self.digest = digest }
        } catch {
            guard seq == refreshSeq else { return }
            self.error = (error as? APIError)?.userMessage ?? error.localizedDescription
        }
        if seq == refreshSeq { loading = false }
    }

    private func refreshHealth() async {
        do {
            let health = try await api.health()
            healthMessage = health.deepseekConfigured == true
                ? "DeepSeek 已配置"
                : "DeepSeek 未配置，使用本地启发式分析"
        } catch {
            healthMessage = "资料服务暂时无法连接"
        }
    }

    /// Fetches the full item. With `settleAfter`, the result is held until
    /// that long after the call, so a page that is still opening is not
    /// re-laid out mid-transition.
    func loadFull(_ id: String, settleAfter delay: Duration = .zero) async {
        if let current = fullItems[id], !current.contentText.isEmpty { return }
        guard fullLoads.insert(id).inserted else { return }
        defer { fullLoads.remove(id) }
        let start = ContinuousClock.now
        if let full = try? await api.item(id: id) {
            let wait = delay - start.duration(to: .now)
            if wait > .zero { try? await Task.sleep(for: wait) }
            fullItems[id] = full
            replace(full)
        }
    }

    private func schedulePendingPolls() {
        for item in items where item.analysisPending {
            guard analysisPolls.insert(item.id).inserted else { continue }
            Task { [weak self] in
                guard let self else { return }
                defer { self.analysisPolls.remove(item.id) }
                for _ in 0..<20 {
                    try? await Task.sleep(for: .seconds(3))
                    guard let updated = try? await self.api.item(id: item.id) else { continue }
                    self.fullItems[item.id] = updated
                    self.replace(updated)
                    if !updated.analysisPending { break }
                }
            }
        }
    }

    /// Covers that still point at the source CDN tend to rot; the backend can
    /// recover them by re-reading the page.
    private func refreshStaleCovers() async {
        let stale = items.filter(shouldRefreshCover).prefix(3)
        for item in stale {
            autoCoverTried.insert(item.id)
            await refreshCover(item)
        }
    }

    private func shouldRefreshCover(_ item: LinkItem) -> Bool {
        let image = item.imageURL?.trimmingCharacters(in: .whitespaces) ?? ""
        if image.isEmpty || image.hasPrefix("/media/") || image.contains("/media/cover-") { return false }
        if autoCoverTried.contains(item.id) || coverRefreshes.contains(item.id) { return false }
        return true
    }

    // MARK: - Analysis

    /// Analyses every link in the text. Calls may overlap freely: each one is
    /// its own task in `tasks`.
    @discardableResult
    func analyzeSharedText(_ text: String, sourceApp: String?) async -> [LinkItem] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let jobID = tasks.newJobID()
        tasks.start(jobID: jobID, sharedText: text, sourceApp: sourceApp)
        do {
            let analyzed = try await api.analyzeLinks(sharedText: text, sourceApp: sourceApp, jobID: jobID)
            for item in analyzed { fullItems[item.id] = item }
            tasks.settle(jobID: jobID, items: analyzed)
            await refresh()
            return analyzed
        } catch {
            tasks.fail(jobID: jobID, error: (error as? APIError)?.userMessage ?? error.localizedDescription)
            return []
        }
    }

    func retry(_ task: AnalysisTask) {
        tasks.dismiss(task)
        let text = task.url.isEmpty ? task.sharedText : task.url
        Task { await analyzeSharedText(text, sourceApp: task.sourceApp) }
    }

    // MARK: - Item mutations

    func updateStatus(_ item: LinkItem, to status: String) async {
        guard let updated = try? await api.updateStatus(id: item.id, status: status) else { return }
        replace(updated)
        statusFilter = StatusFilter(rawValue: status) ?? statusFilter
        await refresh()
    }

    func editItem(_ item: LinkItem, category: String, keywords: [String], notes: String) async {
        guard let updated = try? await api.updateItem(id: item.id, category: category, keywords: keywords, notes: notes) else { return }
        replace(updated)
        await refresh()
    }

    func hideFromHero(_ item: LinkItem) {
        heroHidden.insert(item.id)
        SettingsStore.heroHiddenIDs = heroHidden
    }

    func delete(_ item: LinkItem) async -> Bool {
        do {
            try await api.deleteItem(id: item.id)
            items.removeAll { $0.id == item.id }
            fullItems[item.id] = nil
            await refresh()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func reanalyze(_ item: LinkItem) async {
        guard let updated = try? await api.reanalyze(id: item.id) else { return }
        replace(updated)
        await refresh()
    }

    func refreshCover(_ item: LinkItem) async {
        guard coverRefreshes.insert(item.id).inserted else { return }
        defer { coverRefreshes.remove(item.id) }
        guard let updated = try? await api.refreshCover(id: item.id) else { return }
        replace(updated)
    }

    func refreshContent(_ item: LinkItem) async {
        guard let updated = try? await api.refreshContent(id: item.id) else { return }
        fullItems[item.id] = updated
        replace(updated)
    }

    /// Marks the item read right away (the home page re-picks its lead),
    /// then tells the backend. A failed call is retried on the next open.
    func markOpened(_ item: LinkItem, settleAfter delay: Duration = .zero) async {
        if delay > .zero { try? await Task.sleep(for: delay) }
        let now = Date()
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].openedAt = now }
        fullItems[item.id]?.openedAt = now
        guard let updated = try? await api.markOpened(id: item.id) else { return }
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].openedAt = updated.openedAt }
        fullItems[item.id]?.openedAt = updated.openedAt
    }

    private func replace(_ updated: LinkItem) {
        if let index = items.firstIndex(where: { $0.id == updated.id }) {
            items[index] = updated
        }
    }

    // MARK: - Clipboard & share sheet

    /// Reads the clipboard and, if it holds a not-yet-seen link, analyzes it
    /// in the background — no confirmation tap.
    func maybeImportClipboard() async {
        guard bootstrapped, !clipboardInFlight else { return }
        clipboardInFlight = true
        defer { clipboardInFlight = false }
        if handledClipboard.last == nil, let saved = SettingsStore.lastClipboardImport {
            handledClipboard.seed(saved)
        }
        // Only reading the text shows iOS's paste prompt. The change count,
        // `hasStrings` and pattern detection don't, so ask only when the
        // clipboard changed since last time and actually holds a link.
        let board = UIPasteboard.general
        let count = board.changeCount
        guard count != SettingsStore.lastClipboardChangeCount else {
            #if DEBUG
            print("clipboard-debug: unchanged, skip")
            #endif
            return
        }
        SettingsStore.lastClipboardChangeCount = count
        guard board.hasStrings, await Self.clipboardHoldsLink() else {
            #if DEBUG
            print("clipboard-debug: no link, skip")
            #endif
            return
        }
        #if DEBUG
        print("clipboard-debug: link detected, reading")
        #endif
        // The read waits on the prompt; off the main actor the library keeps
        // drawing and scrolling behind it.
        let text = await Task.detached(priority: .userInitiated) { UIPasteboard.general.string }.value
        guard let text,
              let url = LinkScanner.firstURL(in: text),
              !handledClipboard.contains(url)
        else { return }
        #if DEBUG
        print("clipboard-debug: read", url)
        if UserDefaults.standard.bool(forKey: "clipboardDryRun") { return }
        #endif
        handledClipboard.insert(url)
        SettingsStore.lastClipboardImport = url
        await analyzeSharedText(url, sourceApp: "clipboard")
    }

    /// Whether the clipboard looks like it holds a link, without reading it.
    private static func clipboardHoldsLink() async -> Bool {
        await withCheckedContinuation { continuation in
            UIPasteboard.general.detectPatterns(for: [\.probableWebURL, \.links]) { result in
                let found = (try? result.get()) ?? []
                continuation.resume(returning: !found.isEmpty)
            }
        }
    }

    /// Links handed over by the share extension through the App Group.
    func importPendingShares() async {
        let pending = SharedInbox.takePendingTexts()
        for text in pending {
            await analyzeSharedText(text, sourceApp: "system_share_sheet")
        }
    }

    func openSearch() {
        searchOpen = true
        tab = .library
    }

    func stop() {
        tasks.stop()
        queryTask?.cancel()
    }
}

/// The links already imported from the clipboard or share sheet.
@MainActor
final class HandledClipboard {
    private var values = Set<String>()
    var last: String?

    func seed(_ value: String) {
        last = value
        values.insert(value)
    }

    func contains(_ value: String) -> Bool { values.contains(value) }

    func insert(_ value: String) {
        last = value
        values.insert(value)
    }
}

/// Tiny bridge to the share extension: it writes what was shared, the app
/// drains it on open and on becoming active.
enum SharedInbox {
    private static let key = "share.pendingTexts"

    static func enqueue(_ text: String) {
        var pending = SettingsStore.defaults.stringArray(forKey: key) ?? []
        pending.append(text)
        SettingsStore.defaults.set(Array(pending.suffix(20)), forKey: key)
    }

    static func takePendingTexts() -> [String] {
        var pending = SettingsStore.defaults.stringArray(forKey: key) ?? []
        let flushed = SettingsStore.defaults.string(forKey: key + ".flushed")
        if let flushed {
            pending.append(flushed)
            SettingsStore.defaults.removeObject(forKey: key + ".flushed")
        }
        SettingsStore.defaults.removeObject(forKey: key)
        return pending
    }
}