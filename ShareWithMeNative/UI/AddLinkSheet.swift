import SwiftUI

/// Collect a link: paste or type shared text, optionally pull it from the
/// clipboard, then hand it to the task capsule so the next one can be added
/// straight away.
struct AddLinkSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorText: String?
    private var runningCount: () -> Int

    init(runningCount: @escaping () -> Int = { 0 }) {
        self.runningCount = runningCount
    }

    private static let platforms = ["小红书", "今日头条", "哔哩哔哩", "知乎", "微博", "抖音", "YouTube", "X"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if runningCount() > 0 {
                        Label("\(runningCount()) 个链接正在解析，新的链接会同时加入队列", systemImage: "arrow.triangle.2.circlepath")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(Self.platforms, id: \.self) { platform in
                                HStack(spacing: 4) {
                                    PlatformBrandMark(platform: platform, size: 16, flat: true)
                                    Text(platform)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(.quaternary.opacity(0.5), in: Capsule())
                            }
                        }
                    }
                    .scrollIndicators(.hidden)

                    TextField("粘贴分享文本或链接", text: $text, axis: .vertical)
                        .lineLimit(4...8)
                        .padding(12)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            Button {
                                paste()
                            } label: {
                                Label("粘贴", systemImage: "doc.on.clipboard")
                                    .font(.footnote)
                                    .padding(8)
                            }
                        }

                    if let errorText {
                        Label(errorText, systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button {
                        collect()
                    } label: {
                        Label("解析并收集", systemImage: "sparkles")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("收集链接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                // Offer what the user most likely copied, without importing it
                // behind their back (the library already auto-imports links).
                if text.isEmpty, UIPasteboard.general.hasStrings,
                   let copied = UIPasteboard.general.string, !copied.isEmpty {
                    text = copied
                }
            }
        }
    }

    private func paste() {
        guard let value = UIPasteboard.general.string, !value.isEmpty else {
            errorText = "剪切板里没有可解析文本"
            return
        }
        text = value
        errorText = nil
    }

    private func collect() {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            errorText = "请先粘贴分享文本或链接"
            return
        }
        // Hand off and close: the capsule shows progress while the next link
        // can already be added.
        Task { await model.analyzeSharedText(value, sourceApp: nil) }
        dismiss()
    }
}

/// Filter and sort the library.
struct LibraryFilterSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("状态") {
                    Picker("状态", selection: Binding(
                        get: { model.statusFilter },
                        set: { model.setStatusFilter($0) }
                    )) {
                        ForEach(StatusFilter.allCases) { filter in
                            Text(filter.label).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("排序") {
                    Picker("排序", selection: Binding(
                        get: { model.sortMode },
                        set: { model.setSort($0) }
                    )) {
                        ForEach(SortMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                if let categories = model.stats?.categories, !categories.isEmpty {
                    Section("收藏夹") {
                        ForEach(categories.prefix(10), id: \.name) { folder in
                            choiceRow(folder.name, "\(folder.count)", selected: model.category == folder.name) {
                                model.toggleCategory(folder.name)
                            }
                        }
                    }
                }
                if let platforms = model.stats?.platforms, !platforms.isEmpty {
                    Section("来源平台") {
                        ForEach(platforms.prefix(12), id: \.platform) { bucket in
                            choiceRow(bucket.platform, "\(bucket.count)", selected: model.platform == bucket.platform, brand: true) {
                                model.togglePlatform(bucket.platform)
                            }
                        }
                    }
                }
            }
            .navigationTitle("筛选资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("恢复默认") {
                        if model.statusFilter != .active { model.setStatusFilter(.active) }
                        if model.sortMode != .newest { model.setSort(.newest) }
                        if !model.category.isEmpty { model.toggleCategory(model.category) }
                        if !model.platform.isEmpty { model.togglePlatform(model.platform) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func choiceRow(_ title: String, _ count: String, selected: Bool, brand: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if brand { PlatformBrandMark(platform: title, size: 18, flat: true) }
                Text(title).foregroundStyle(.primary)
                Spacer()
                Text(count).foregroundStyle(.secondary)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}