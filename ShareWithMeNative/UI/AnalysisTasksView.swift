import SwiftUI

/// Floating glass capsule above the tab bar: how many links are being read,
/// a brief "已整理 N 条" when they land, and failed links until dealt with.
/// Tapping it opens the per-link step list.
struct AnalysisStatusCapsule: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    var open: () -> Void

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        let tasks = model.tasks
        let visible = !tasks.tasks.isEmpty
        let running = tasks.running
        let failed = tasks.failed
        let done = tasks.finished

        let leading: (symbol: String?, progress: Double?, tint: Color) = {
            if !running.isEmpty {
                let average = running.map(\.progress).reduce(0, +) / Double(running.count)
                return (nil, average, tokens.accent)
            }
            if !failed.isEmpty { return ("exclamationmark", nil, tokens.danger) }
            return ("checkmark", nil, tokens.success)
        }()

        let title: String = {
            if !running.isEmpty {
                return running.count == 1 ? "正在解析 1 个链接" : "\(running.count) 个链接解析中"
            }
            if !failed.isEmpty { return "\(failed.count) 个链接解析失败" }
            return "已整理 \(done.count) 条"
        }()

        let detail: String? = {
            if !running.isEmpty {
                return running.count == 1 ? running[0].label : (failed.isEmpty ? nil : "\(failed.count) 个失败")
            }
            if !failed.isEmpty { return "点按重试" }
            return nil
        }()

        Button(action: open) {
            HStack(spacing: 9) {
                ZStack {
                    if let progress = leading.progress {
                        Circle().stroke(tokens.ink.opacity(0.1), lineWidth: 2.4)
                        Circle()
                            .trim(from: 0, to: max(0.04, progress))
                            .stroke(tokens.accent, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: 0.5), value: progress)
                    } else if let symbol = leading.symbol {
                        Circle().fill(leading.tint.opacity(0.14))
                        Image(systemName: symbol)
                            .font(.system(size: 9.5, weight: .heavy))
                            .foregroundStyle(leading.tint)
                    }
                }
                .frame(width: 20, height: 20)

                (
                    Text(title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(tokens.ink)
                    + (detail.map { Text("  ·  \($0)").font(.system(size: 13.5, weight: .medium)).foregroundStyle(tokens.mutedInk) } ?? Text(""))
                )
                .lineLimit(1)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tokens.mutedInk)
            }
            .padding(.horizontal, 13)
            .frame(height: 44)
            .liquidGlassCapsule(interactive: true)
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .accessibilityLabel("\(title)，查看解析进度")
        .frame(maxWidth: .infinity)
        .opacity(visible ? 1 : 0)
        .offset(y: visible ? 0 : 24)
        .scaleEffect(visible ? 1 : 0.92)
        .allowsHitTesting(visible)
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: visible)
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: taskSignature(tasks))
    }

    private func taskSignature(_ center: AnalysisTaskCenter) -> String {
        center.tasks.map { "\($0.id):\($0.state.rawValue):\($0.steps.count)" }.joined(separator: "|")
    }
}

/// The per-link step lists.
struct AnalysisTasksSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var addLinkPresented = false

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        let tasks = model.tasks
        let ordered = tasks.ordered
        let running = tasks.running.count
        let failed = tasks.failed.count
        let summary = [
            running > 0 ? "\(running) 个进行中" : nil,
            failed > 0 ? "\(failed) 个失败" : nil,
            running == 0 && failed == 0 && !ordered.isEmpty ? "全部完成" : nil,
        ].compactMap { $0 }.joined(separator: " · ")

        NavigationStack {
            Group {
                if ordered.isEmpty {
                    ContentUnavailableView {
                        Label("没有进行中的解析", systemImage: "checkmark.circle")
                    } description: {
                        Text("从其他 App 分享链接，或在资料库里点 ＋ 收集。")
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(ordered) { task in
                                TaskCard(task: task)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("解析进度")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !summary.isEmpty {
                        Text(summary).font(.footnote).foregroundStyle(tokens.mutedInk)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                        addLinkPresented = true
                    } label: {
                        Label("再收集一个", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $addLinkPresented) {
                AddLinkSheet { model.tasks.running.count }
                    .presentationDetents([.medium, .large])
            }
        }
    }
}

private struct TaskCard: View {
    let task: AnalysisTask
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        let failed = task.state == .failed
        let done = task.state == .done
        let tint = failed ? tokens.danger : done ? tokens.success : tokens.accent

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    if task.isRunning {
                        Circle().stroke(tokens.ink.opacity(0.1), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: max(0.04, task.progress))
                            .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: 0.5), value: task.progress)
                    } else {
                        Circle().fill(tint.opacity(0.14))
                    }
                    Image(systemName: failed ? "exclamationmark" : done ? "checkmark" : "link")
                        .font(.system(size: task.isRunning ? 0.1 : 15, weight: .bold))
                        .foregroundStyle(tint)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(task.displayName)
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1)
                    Text(
                        [task.host.isEmpty || task.host == task.displayName ? nil : task.host,
                         task.isRunning ? "\(Int(task.progress * 100))%" : task.label]
                            .compactMap { $0 }.joined(separator: " · ")
                    )
                    .font(.system(size: 12.5))
                    .foregroundStyle(failed ? tint : tokens.mutedInk)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            StepTimeline(task: task, tint: tint)

            if failed, let error = task.error, !error.isEmpty {
                Text(error)
                    .font(.system(size: 12.5))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }

            if failed || done {
                HStack(spacing: 8) {
                    Spacer()
                    if failed {
                        Button("移除") { model.tasks.dismiss(task) }
                            .buttonStyle(.bordered)
                            .tint(.secondary)
                        Button {
                            model.retry(task)
                        } label: {
                            Label("重试", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.borderedProminent)
                    } else if let itemID = task.itemID, let item = model.item(id: itemID) ?? model.items.first(where: { $0.id == itemID }) {
                        Button {
                            dismiss()
                            model.openDetail = OpenDetailRequest(item: item)
                        } label: {
                            Label("查看", systemImage: "arrow.up.right")
                        }
                        .buttonStyle(.borderedProminent)
                    } else if task.itemID != nil {
                        // Saved, but not in the current filter's list yet.
                        Button {
                            dismiss()
                            model.tab = .library
                            model.searchOpen = false
                            Task { await model.refresh() }
                        } label: {
                            Label("已收录", systemImage: "checkmark")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .padding(14)
        .liquidGlassRounded(20, tint: nil)
        .accessibilityElement(children: .contain)
    }
}

/// The steps one link has been through, with the current one in motion.
private struct StepTimeline: View {
    let task: AnalysisTask
    let tint: Color

    var body: some View {
        let steps = task.steps.isEmpty ? [task.label] : task.steps
        VStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                let current = index == steps.count - 1
                HStack(spacing: 12) {
                    ZStack {
                        if !current {
                            VStack(spacing: 0) {
                                Color.clear.frame(height: 6)
                                Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1.4)
                            }
                            .offset(y: 12)
                        }
                        Circle()
                            .fill(current && task.isRunning ? tint : .clear)
                            .frame(width: 8, height: 8)
                        Image(systemName: current && task.state == .failed ? "xmark" : "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(current ? tint : .secondary)
                            .opacity(current && task.isRunning ? 0 : 1)
                    }
                    .frame(width: 14, height: 24)
                    Text(step)
                        .font(.system(size: 13, weight: current ? .semibold : .regular))
                        .foregroundStyle(current ? .primary : .secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(height: 24)
            }
        }
    }
}