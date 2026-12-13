import Foundation
import Observation

/// One link being analyzed. Created the moment a link is submitted; the
/// backend's progress stream keeps it up to date.
@Observable
final class AnalysisTask: Identifiable {
    let jobID: String
    let index: Int
    let sharedText: String
    let sourceApp: String?
    var url: String
    var title: String?
    var itemID: String?
    var label: String
    var progress: Double
    var state: AnalysisTaskState
    var error: String?
    /// Steps this link has been through, oldest first.
    var steps: [String]
    /// Set once the progress stream has reported on this link.
    var streamed = false

    init(jobID: String, index: Int, url: String, sharedText: String, sourceApp: String?) {
        self.jobID = jobID
        self.index = index
        self.url = url
        self.sharedText = sharedText
        self.sourceApp = sourceApp
        label = "等待服务器响应"
        progress = 0.02
        state = .running
        steps = []
    }

    var id: String { "\(jobID)#\(index)" }
    var isRunning: Bool { state == .running }

    /// What to call the link before its title arrives.
    var displayName: String {
        if let title, !title.trimmingCharacters(in: .whitespaces).isEmpty { return title }
        if let host = URL(string: url)?.host, !host.isEmpty { return host }
        return url.isEmpty ? "链接" : url
    }

    var host: String { URL(string: url)?.host ?? "" }

    func enter(_ step: String) {
        if !step.isEmpty, steps.last != step { steps.append(step) }
        label = step
    }
}

/// Every link being analyzed, wherever it came from, plus the live step
/// feed. Several submissions can run side by side.
@Observable
final class AnalysisTaskCenter {
    static let settleDelay: Duration = .seconds(2)

    private(set) var tasks: [AnalysisTask] = []
    private var dismissals: [String: Task<Void, Never>] = [:]
    private var jobIDs = Set<String>()
    private var dismissed = Set<String>()
    private var seq = 0
    private var stream: Task<Void, Never>?
    private var api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    var ordered: [AnalysisTask] {
        tasks.sorted { a, b in
            if a.jobID != b.jobID { return a.jobID < b.jobID }
            return a.index < b.index
        }
    }

    var running: [AnalysisTask] { ordered.filter(\.isRunning) }
    var failed: [AnalysisTask] { ordered.filter { $0.state == .failed } }
    var finished: [AnalysisTask] { ordered.filter { $0.state == .done } }
    var isBusy: Bool { !running.isEmpty }

    func useAPI(_ api: APIClient) {
        self.api = api
        stream?.cancel()
        stream = nil
        if isBusy { listen() }
    }

    func newJobID() -> String {
        seq += 1
        let id = "app-\(Int(Date().timeIntervalSince1970 * 1_000_000))-\(seq)"
        jobIDs.insert(id)
        return id
    }

    /// Registers a submission's links straight away so the rows appear before
    /// the backend has answered.
    @discardableResult
    func start(jobID: String, sharedText: String, sourceApp: String?) -> [AnalysisTask] {
        let urls = LinkScanner.urls(in: sharedText)
        let created = (urls.isEmpty ? [""] : urls).enumerated().map { index, url in
            let task = AnalysisTask(jobID: jobID, index: index, url: url, sharedText: sharedText, sourceApp: sourceApp)
            dismissals.removeValue(forKey: task.id)?.cancel()
            return task
        }
        tasks.append(contentsOf: created)
        listen()
        return created
    }

    /// The HTTP request returned. Streamed links keep running until the feed
    /// reports the background AI step done; the rest finish now.
    func settle(jobID: String, items: [LinkItem]) {
        let group = ordered.filter { $0.jobID == jobID }
        for task in group {
            if items.count == group.count, items.indices.contains(task.index) {
                let item = items[task.index]
                if task.title == nil { task.title = item.title }
                if task.itemID == nil { task.itemID = item.id }
            }
            guard task.isRunning else { continue }
            if task.streamed {
                // Safety net if the feed drops before the final event.
                dismissals[task.id]?.cancel()
                dismissals[task.id] = Task { [weak self, weak task] in
                    try? await Task.sleep(for: .seconds(120))
                    guard let self, let task, !Task.isCancelled, task.isRunning else { return }
                    self.finish(task)
                }
            } else {
                finish(task)
            }
        }
    }

    func fail(jobID: String, error: String) {
        for task in tasks where task.jobID == jobID {
            task.enter("解析失败")
            task.state = .failed
            task.error = task.error ?? error
            dismissals.removeValue(forKey: task.id)?.cancel()
        }
    }

    func apply(_ event: AnalysisProgressEvent) {
        guard jobIDs.contains(event.jobID) else { return }
        let key = "\(event.jobID)#\(event.index)"
        guard !(dismissed.contains(key) && task(for: key) == nil) else { return }
        let task = task(for: key) ?? adopt(event)
        guard let task else { return }
        task.streamed = true
        if !event.url.isEmpty { task.url = event.url }
        task.enter(event.label)
        if let title = event.title { task.title = title }
        if let itemID = event.itemID { task.itemID = itemID }
        task.progress = event.state == .done ? 1 : event.progress
        task.state = event.state
        if let error = event.error { task.error = error }
        if !task.isRunning { scheduleDismissal(task) }
    }

    private func task(for key: String) -> AnalysisTask? {
        tasks.first { $0.id == key }
    }

    /// The backend found a link the local scan missed; give it a row.
    private func adopt(_ event: AnalysisProgressEvent) -> AnalysisTask? {
        guard let sibling = tasks.first(where: { $0.jobID == event.jobID }) else { return nil }
        let task = AnalysisTask(
            jobID: event.jobID,
            index: event.index,
            url: event.url,
            sharedText: event.url.isEmpty ? sibling.sharedText : event.url,
            sourceApp: sibling.sourceApp
        )
        tasks.removeAll { $0.jobID == event.jobID && $0.url.isEmpty }
        tasks.append(task)
        return task
    }

    private func finish(_ task: AnalysisTask) {
        task.enter("已整理完成")
        task.state = .done
        task.progress = 1
        scheduleDismissal(task)
    }

    /// Done tasks vanish on their own; failed ones stay until dealt with.
    private func scheduleDismissal(_ task: AnalysisTask) {
        dismissals[task.id]?.cancel()
        guard task.state == .done else { return }
        dismissals[task.id] = Task { [weak self] in
            try? await Task.sleep(for: AnalysisTaskCenter.settleDelay)
            guard !Task.isCancelled else { return }
            self?.remove(task)
        }
    }

    func dismiss(_ task: AnalysisTask) {
        dismissals.removeValue(forKey: task.id)?.cancel()
        remove(task)
    }

    func clearFinished() {
        for task in tasks where !task.isRunning { dismiss(task) }
    }

    private func remove(_ task: AnalysisTask) {
        dismissed.insert(task.id)
        tasks.removeAll { $0.id == task.id }
        if !isBusy {
            stream?.cancel()
            stream = nil
        }
    }

    private func listen() {
        guard stream == nil else { return }
        let events = api.progressEvents()
        stream = Task { [weak self] in
            for await event in events {
                guard !Task.isCancelled else { break }
                await MainActor.run { self?.apply(event) }
            }
        }
    }

    func stop() {
        stream?.cancel()
        stream = nil
        for task in dismissals.values { task.cancel() }
        dismissals.removeAll()
    }
}