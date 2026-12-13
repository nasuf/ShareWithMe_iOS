import SwiftUI
import UniformTypeIdentifiers

/// Settings: theme, backup and restore, the backend connection, the AI
/// analyser check, and the system share entry.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var backendURL = SettingsStore.backendURL
    @State private var apiToken = SettingsStore.apiToken
    @State private var importPresented = false
    @State private var exportPresented = false
    @State private var exportText = ""
    @State private var exportName = "share-with-me.json"
    @State private var toast: String?

    var body: some View {
        let tokens = AppTokens(brightness: scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(eyebrow: "", title: "设置", subtitle: "连接、备份与系统分享入口。")

                group("外观") {
                    SettingsRow(icon: "circle.lefthalf.filled", title: "主题", subtitle: nil, last: true) {
                        ThemePicker(selection: model.themeMode) { model.setTheme($0) }
                    }
                }

                group("资料管理") {
                    SettingsLinkRow(icon: "doc.plaintext", title: "复制 Markdown", subtitle: "适合阅读与迁移到笔记软件") {
                        copyExport(markdown: true)
                    }
                    SettingsLinkRow(icon: "curlybraces", title: "复制 JSON 备份", subtitle: "保留完整结构化内容") {
                        copyExport(markdown: false)
                    }
                    SettingsLinkRow(icon: "square.and.arrow.down", title: "导入 JSON 备份", subtitle: "合并已有资料与标签", last: true) {
                        importPresented = true
                    }
                }

                group("服务连接") {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Backend URL", text: $backendURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        SecureField("API Token（可选）", text: $apiToken)
                        HStack(spacing: 8) {
                            Button {
                                saveBackend()
                            } label: {
                                Label("保存并测试", systemImage: "checkmark")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            Button {
                                backendURL = BuildConfig.defaultBackendURL
                                apiToken = BuildConfig.defaultAPIToken
                                saveBackend()
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("恢复默认地址")
                        }
                    }
                    .padding(16)

                    ConnectionStatus(message: model.healthMessage ?? "等待连接")
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)

                    SettingsLinkRow(
                        icon: "brain",
                        title: "检测 AI 分析服务",
                        subtitle: "验证摘要、收藏夹与关键词能力",
                        loading: model.checkingAnalyzer
                    ) {
                        Task { await model.checkAnalyzer() }
                    }
                    if let status = model.analyzerStatus {
                        AnalyzerBanner(status: status)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                    }
                    if !model.isConfigured {
                        Text("未填写 API Token 时，后端需要允许匿名访问。")
                            .font(.footnote)
                            .foregroundStyle(tokens.mutedInk)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                    }
                }

                group("系统能力") {
                    SettingsRow(icon: "square.and.arrow.up", title: "系统分享入口", subtitle: "从其他 App 分享文本与链接", last: true) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("分享面板里的「ShareWithMe」会把链接交给后台解析；剪贴板里有新链接时，打开展示页也会自动收集。")
                                .font(.footnote)
                                .foregroundStyle(tokens.mutedInk)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                    }
                }

                Text("ShareWithMe · 原生 iOS")
                    .font(.footnote)
                    .foregroundStyle(tokens.mutedInk)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 18)
            .padding(.top, 72)
            .padding(.bottom, 140)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .liquidGlassCapsule(interactive: false)
                    .padding(.bottom, 100)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: toast)
        .sheet(isPresented: $importPresented) {
            ImportJSONSheet()
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(30)
        }
        .sheet(isPresented: $exportPresented) {
            ExportSheet(text: exportText, filename: exportName)
        }
        .onChange(of: model.healthMessage) { _, value in
            if let value { present(value) }
        }
    }

    @ViewBuilder
    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
            VStack(spacing: 0) { content() }
                .background(.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06))
                }
        }
    }

    private func saveBackend() {
        Task {
            do {
                try await model.setBackend(url: backendURL, token: apiToken)
                backendURL = SettingsStore.backendURL
                await model.checkAnalyzer()
                if model.error == nil {
                    present("已保存，连接正常")
                } else {
                    present(model.error ?? "连接失败")
                }
            } catch {
                present(error.localizedDescription)
            }
        }
    }

    private func copyExport(markdown: Bool) {
        Task {
            do {
                let text = markdown ? try await model.api.exportMarkdown() : try await model.api.exportJSON()
                UIPasteboard.general.string = text
                exportText = text
                exportName = markdown ? "share-with-me.md" : "share-with-me.json"
                exportPresented = true
                present(markdown ? "Markdown 已复制" : "JSON 备份已复制")
            } catch {
                present("导出失败：\(error.localizedDescription)")
            }
        }
    }

    private func present(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if toast == message { toast = nil }
        }
    }
}

/// A row that carries a control or explanation beneath its title.
struct SettingsRow<Content: View>: View {
    let icon: String
    let title: String
    let subtitle: String?
    var last = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(.tint)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16))
                    if let subtitle {
                        Text(subtitle).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            content()
            if !last { Divider().padding(.leading, 54) }
        }
    }
}

/// A row that acts when tapped and shows a spinner while it is working.
struct SettingsLinkRow: View {
    let icon: String
    let title: String
    let subtitle: String
    var last = false
    var loading = false
    var action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.system(size: 17))
                        .foregroundStyle(.tint)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 16)).foregroundStyle(.primary)
                        Text(subtitle).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 58)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !last { Divider().padding(.leading, 54) }
        }
    }
}

private struct ConnectionStatus: View {
    let message: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let healthy = message.contains("已配置") || message.contains("正常")
        HStack(spacing: 8) {
            Image(systemName: healthy ? "checkmark.circle" : "info.circle")
                .font(.system(size: 15))
                .foregroundStyle(healthy ? (scheme == .dark ? hex(0x6EE7A0) : hex(0x3B7D56)) : .secondary)
            Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct AnalyzerBanner: View {
    let status: AnalyzerStatus
    var body: some View {
        let ready = status.deepseekConfigured == true
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: ready ? "checkmark.seal" : "exclamationmark.triangle")
                .foregroundStyle(ready ? .green : .orange)
            Text(status.message ?? (ready ? "AI 分析服务可用" : "未配置 AI 服务，使用本地启发式分析"))
                .font(.footnote)
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// The theme switcher: the same three-way glass segmented control as the app
/// had, now the system's own glass segmented picker.
private struct ThemePicker: View {
    let selection: AppThemeMode
    let onChange: (AppThemeMode) -> Void

    var body: some View {
        Picker("主题", selection: Binding(get: { selection }, set: { onChange($0) })) {
            ForEach(AppThemeMode.allCases) { mode in
                Label(mode.label, systemImage: mode.icon).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
        .labelsHidden()
    }
}

private struct ImportJSONSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("把之前导出的 JSON 备份整段粘贴进来，和现有资料合并。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                HStack {
                    Button {
                        text = UIPasteboard.general.string ?? ""
                    } label: {
                        Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                    }
                    Spacer()
                    Button {
                        busy = true
                        Task {
                            let result = await model.importJSONBackup(text)
                            busy = false
                            if let result {
                                message = "导入完成：新增 \(result.createdCount ?? 0)，合并 \(result.mergedCount ?? 0)"
                                dismiss()
                            } else {
                                message = model.error
                            }
                        }
                    } label: {
                        if busy { ProgressView() } else { Text("导入").bold() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .navigationTitle("导入 JSON 备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }
}

/// A share sheet for the exported text, so it can go to files or other apps.
private struct ExportSheet: UIViewControllerRepresentable {
    let text: String
    let filename: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}